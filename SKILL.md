---
name: hw-maximizer
description: 榨干宿主机全部硬件性能、消除算力浪费。先 probe 硬件画像（CPU 拓扑/NUMA/内存/GPU/磁盘类型），再按瓶颈类型选满载配方（compute-bound 进程池、accelerator offload、IO 异步并发、memory-bound 批大小），用阶梯加压实测找吞吐饱和点，护栏防 OOM 与交互抢占。触发：跑得慢、CPU 没吃满、GPU 空闲、加速、并行、充分利用硬件、算力浪费、压测、批处理提速、榨干性能。
---

# 硬件满载 hw-maximizer

> 一句话：**满载 ≠ 把所有核拉满**。满载 = 让**瓶颈资源饱和**、非瓶颈资源不排队。加速比上限由瓶颈资源（Amdahl 定律）决定，先找到它，再把资源喂给它。

## 核心判别：瓶颈在哪一类资源

| 类型 | 症状 | 满载手段 | 并行度 |
|---|---|---|---|
| **compute-bound** | CPU 单核 100%、GIL 打满 | 多进程、编译 -j、向量化 | = **物理核**（超线程对纯算力增益小） |
| **memory-bound** | CPU 未满但慢、swap | 大批块、减拷贝、NUMA 本地、polars/arrow | **少而大**的 worker |
| **IO-bound** | CPU 空闲、等盘/等网 | 异步并发、预取、批合并、aria2 | 逻辑核 ×2~4（可远超核数） |
| **accelerator-bound** | GPU/加速卡利用率低 | offload 大块、流水线重叠、显存内批最大化 | 按**显存/算力**切分 |
| **serial-bound** | 前面几步串行吃掉 80% 墙钟 | 先压串行段（Amdahl），再谈并行 | 并行无用，改算法 |

先跑 `probe.sh` 画像 → 对照症状表定类 → 查 `references/recipes.md` 拿配方 → `bench.py` 定饱和点 → 落地并实测验收。

## 工作流（F0→F5）

**F0 画像**：`sh scripts/probe.sh`（CPU 逻辑/物理核、NUMA 节点、内存、GPU 型号与显存、磁盘旋转/SSD、可用并行度建议）。

**F1 判别瓶颈**：跑 30 秒负载采样（`top`/`nvidia-smi dmon`/`iostat`），看谁先到 100%：
- CPU 到 100% 而 GPU 闲 → compute-bound（或该 offload）
- CPU 闲而 IO wait 高 → IO-bound
- 都不到 100% 但慢 → 存疑，看锁竞争/GC/串行段

**F2 选配方**：按判别结果取 `references/recipes.md` 对应条目（Python/编译/下载/图像视频/ML 训练/数据处理各一套）。

**F3 阶梯加压（关键步骤，禁止跳过）**：`python3 scripts/bench.py` 从 1、2、4、8… 逐档加压，测每档吞吐与并行效率；效率跌破 75% 即为**饱和点**。继续加并发只会进抖动区（上下文切换、锁、带宽争抢），吞吐反而下降。
- 真实工作负载：`python3 scripts/bench.py --cmd "你的命令"`（强扩展测试，报相对 1 并发的加速比）。

**F4 实测验收**：给出 **before/after 数字**（墙钟、吞吐、资源利用率）。加速比必须解释得通（≤ Amdahl 上限）；≥1.3× 才值得固化，否则记录「已探明瓶颈、无收益」——这也是有效结论。

**F5 上护栏**（不可省）：
- CPU 留 1–2 逻辑核给系统/交互（`jobs = physical - 1`，交互敏感机器 -2）
- 内存峰值 ≤ 85%，超了必须分块（OOM 是唯一不可回退的事故）
- 记录 baseline 命令与原参数，**一键可回退**
- 长任务放后台 + 定期采样，避免「跑满一小时后被 OOM killer 杀掉」

## 加速比天花板（先算，再动手）

设串行段占比 p，理论加速上限 = 1/p。若你的任务 30% 时间花在单线程解析上，那么不管多少核都只能快 3.3×——**先把串行段并行化或移除**，收益远大于调并发数。

## 硬护栏

1. **没实测不算数**：不准说「应该更快」，必须 before/after 数字
2. 并行度不超过 F3 实测饱和点（超了是负收益，不是「更努力」）
3. 不碰系统级配置（不改调度器、不锁频、不超频、不停别人进程）——只在自己进程内榨干
4. GPU 任务必须先查显存余量，显存不足即降批或 CPU fallback，不赌 OOM
5. 交互敏感场景（共享开发机/笔记本电池）默认留余量，满载需用户明确同意
6. 所有提速必须可回退：改前记录原命令与参数

## 脚本速查

| 脚本 | 用途 |
|---|---|
| `scripts/probe.sh` | 硬件画像 + 并行度建议（key=value，`--json` 可机器读） |
| `scripts/bench.py` | 阶梯加压测吞吐饱和点；`--cmd` 跑真实负载做强扩展测试 |

```bash
sh scripts/probe.sh
python3 scripts/bench.py                    # 内置 CPU 基准，找饱和点
python3 scripts/bench.py --cmd "make -j{n}" # 真实负载：{n} 替换为并发档位
python3 scripts/bench.py --max 32 --json
```

## 与其它 skill 挂接

- **miraagent-subagent**：本地推理节点吃满 GPU，把机械子任务下放，省云端 token
- **swarm-orchestrator**：蜂群并发度应按本 skill 实测饱和点设置，而非拍脑袋 ≤6
- **autopilot-skill**：长任务满载跑时用它的落盘+续跑兜底，OOM 后可从断点恢复
