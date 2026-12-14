# hw-maximizer 硬件满载

> **榨干每一分硬件性能，零算力浪费。** 一个 agent skill：先给宿主机做硬件画像，判别真正的瓶颈资源，套用对应的饱和配方，再用实测数字证明提速——而不是无脑多开线程。

## 核心观点

「满载」**不是**把所有核钉在 100%，而是让**瓶颈资源饱和**、非瓶颈资源从不排队。对已经饱和的资源继续加 worker 是负功：上下文切换、锁竞争、带宽争抢会让它更慢。加速比天花板由 Amdahl 定律决定——先找到它，再把资源喂给那一个瓶颈。

| 瓶颈 | 症状 | 饱和配方 | 并行度 |
|---|---|---|---|
| **compute-bound** | 单核 100% | 多进程、`make -j`、向量化 | = **物理核** |
| **memory-bound** | CPU 40–70%，加并发不涨 | 列式数据、分块、NUMA 本地、少而大 | **更少**，不是更多 |
| **IO-bound** | CPU 闲、iowait 高 | 异步预取、批合并、aria2 | 逻辑核 × 2–4 |
| **accelerator-bound** | GPU 利用率 < 50% | offload 大块、流重叠、批大小吃满显存 | 按显存 |
| **serial-bound** | 加速比 ≪ 核数 | profiling 后并行化/消除串行段 | 加并发无用 |

## 目录

```
hw-maximizer/
├── SKILL.md                       # 协议：F0–F5 流程、护栏、Amdahl
├── scripts/probe.sh               # 硬件画像（CPU 拓扑/NUMA/内存/GPU/磁盘）
├── scripts/bench.py               # 阶梯加压 → 实测饱和点
├── references/recipes.md          # 按瓶颈分类的配方（Python/编译/IO/ML/数据）
├── templates/capacity-report.md   # before/after 报告模板
├── README.md
└── LICENSE                        # MIT
```

## 快速开始

```bash
sh scripts/probe.sh                  # 我在什么机器上跑？
python3 scripts/bench.py             # 我到底在哪里饱和？
```

`probe.sh` 在小容器上的实测输出：

```
cpu_logical=2   cpu_physical=1   cpu_hyperthread=on
mem_total_gb=3  gpu_backend=none  disk=ssd
recommend_cpu_jobs=1  recommend_io_jobs=6
```

`bench.py` —— 阶梯并发，看吞吐与并行效率：

```
 jobs   wall_s  throughput  speedup efficiency
    1    0.896       1.116     1.00       100%
    2    1.701       1.176     1.05        52%

saturation_jobs=1   ← 超过此档，多开的并发是负功
```

**2 并发只有 52% 效率，这就是全部意义**：在这台 1 物理核机器上开 8 个 worker 看起来「很忙」，实际毫无产出。这个工具不让你浪费算力。

### 真实工作负载（强扩展测试）

```bash
python3 scripts/bench.py --cmd "make -j{n}" --max 16
python3 scripts/bench.py --json      # 机器可读
```

## 工作流（F0 → F5）

1. **F0 画像**——`probe.sh`：逻辑/物理核、超线程、NUMA 节点、内存、GPU 型号与显存、磁盘类型、并行度建议
2. **F1 判别**——30 秒负载采样（`top` / `nvidia-smi dmon` / `iostat`），谁先到 100%，谁就是瓶颈
3. **F2 配方**——查 `references/recipes.md`
4. **F3 阶梯加压**——强制步骤。找到饱和点，绝不拍脑袋给并发数
5. **F4 验收**——before/after 墙钟、吞吐、利用率；加速比必须解释得通（≤ Amdahl）。≥1.3× 才固化，否则「已探明瓶颈、无收益」也是有效结论
6. **F5 护栏**——留 1–2 核给系统、内存峰值 ≤85%、记录 baseline 命令可一键回退、长任务后台跑并定期采样

## Amdahl 要算清

如果 30% 的时间花在单线程串行解析上，那么不管多少核，最多只能快 **3.3×**。把这段串行并行化或消除，收益大于调任何并发参数。`bench.py` 会告诉你天花板实际落在哪。

## 护栏

1. **没实测不算数**——「应该更快」不是答案
2. 并行度不得超过实测饱和点
3. 不碰系统级配置（不改调度器、不锁频、不超频、不停别人进程）——只在自家进程内榨干
4. GPU 先查显存余量，不足就降批，不赌 OOM
5. 共享开发机/笔记本电池供电：默认留余量，满载需用户明确同意
6. 一切可回退：改前记录原命令与参数

## 配套

- [miraagent-subagent](https://github.com/Lemu777/MiraAgent)——吃满本地 GPU 做免费推理，省云端 token
- [swarm-orchestrator-skill](https://github.com/Lemu777/swarm-orchestrator-skill)——蜂群并发度应按本 skill 实测饱和点设置，而非拍脑袋
- [autopilot-skill](https://github.com/Lemu777/autopilot-skill)——长任务满载跑，OOM 中断后可续跑

## 许可

MIT
