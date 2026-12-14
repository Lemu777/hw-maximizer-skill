# 硬件满载报告 · <任务名>

## 1. 硬件画像（probe.sh 输出）

```
cpu_model=
cpu_logical=            cpu_physical=          hyperthread=
numa_nodes=             mem_total_gb=
gpu=                                          disk=
```

## 2. 瓶颈判别

- 30 秒负载采样结果：CPU ___% / GPU ___% / iowait ___% / 内存 ___%
- **判定类型**：compute-bound / memory-bound / IO-bound / accelerator-bound / serial-bound
- 依据：

## 3. 阶梯加压实测（bench.py）

| jobs | wall_s | throughput | speedup | efficiency |
|---|---|---|---|---|
| 1 | | | | |
| 2 | | | | |
| 4 | | | | |
| 8 | | | | |

- **饱和点 saturation_jobs = ___**（效率跌破 75% 前最后一档）
- 采用的并行度 = ___

## 4. 落地改动

| 项 | before | after |
|---|---|---|
| 命令/参数 | | |
| 并行度 | | |
| 环境变量 | | |

## 5. 验收

| 指标 | before | after | 判定 |
|---|---|---|---|
| 墙钟 | | | |
| 吞吐 | | | |
| 瓶颈资源利用率 | | | |
| 内存峰值 | | | |

- Amdahl 上限 = __×，实测 __×，解释：

## 6. 护栏与回退

- 保留核数：___
- 内存护栏：___
- 回退命令：`___`
- 结论：固化 / 已探明瓶颈无收益
