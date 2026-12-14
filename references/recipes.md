# 满载配方库

按瓶颈类型取用。所有配方都遵循同一原则：**先把瓶颈资源喂到饱和，再停**（饱和点用 `bench.py` 实测）。

## A. compute-bound（CPU 算力是瓶颈）

**判据**：单进程 CPU 接近 100%，多进程能线性提升到物理核。

| 场景 | 配方 |
|---|---|
| Python 纯计算 | `multiprocessing.Pool(physical-1)`；避开 GIL；重的用 `ProcessPoolExecutor` |
| Python 有 C 扩展（numpy） | 线程可并行但 BLAS 自带线程池——**必须** `OMP_NUM_THREADS=1` 再开进程，否则 n×n 线程争抢反而慢 |
| 编译 | `make -j$(physical-1)`；`ccache`/`sccache` 复用；Ninja 替代 make |
| 批量脚本 | `xargs -P $(physical-1)` 或 GNU `parallel -j` |
| 向量化 | 优先 numpy/numba 向量化，收益常大于加核 |

**坑**：超线程对纯浮点几乎无增益，`-j32` 在 16 物理核机器上通常比 `-j16` 慢 5–15%。

## B. memory-bound（带宽/容量是瓶颈）

**判据**：CPU 利用率上不去（40–70%），加大并发吞吐不涨甚至下降；`perf stat` 显示 cache-miss 高。

| 场景 | 配方 |
|---|---|
| 大数据处理 | polars / pyarrow（列式 + 零拷贝）替代 pandas |
| 分块 | 按 L3 缓存大小切块（每块 ≤ 8MB 常有效） |
| NUMA | `numactl --localalloc --cpubind=0` 绑定本地内存；单机多路必须做 |
| 并行度 | **降低** worker 数（每 worker 吃满带宽即可），不是提高 |
| 避免拷贝 | 用 `mmap`、`memoryview`、原地操作（`out=`） |

## C. IO-bound（磁盘/网络是瓶颈）

**判据**：CPU 空闲、`iowait` 高、网络等待明显。

| 场景 | 配方 |
|---|---|
| 批量下载 | `aria2c -x16 -s16 -j$(io_jobs)`；或 `xargs -P` + curl |
| 小文件读 | 并发数可远超核数（io_jobs = 逻辑核×2~4）；合并成大文件减少 seek |
| 数据库 | 批量插入（每批 1k–10k 行）+ 事务包裹；关同步 `synchronous=OFF` 仅限可丢数据场景 |
| 预取 | 读的同时算（pipeline 重叠），不要「读完全部再算」 |
| SSD vs HDD | HDD 上随机并发是灾难，改成顺序大块读 |

## D. accelerator-bound（GPU/NPU 空闲）

**判据**：`nvidia-smi` 利用率 <50%，CPU 却在等。

| 场景 | 配方 |
|---|---|
| 推理 | 批大小调到显存 90%；`torch.inference_mode()`；半精度 |
| 训练 | `DataLoader(num_workers=physical-1, pin_memory=True, persistent_workers=True)`；AMP 混合精度；梯度累积替代大 batch 爆显存 |
| 数据搬运 | 显存内做增强（GPU augmentation），别在 CPU 转一圈 |
| 流水线 | 计算与 H2D 拷贝用 CUDA stream 重叠 |
| 多实例 | 按 `gpu_vram_mb/模型占用` 决定实例数，不是按核数 |

## E. serial-bound（串行段吃掉墙钟）

**判据**：Amdahl 反推——实测加速比远低于核数。

**配方**：先用 profiling 定位串行热点（`py-spy top`、`perf record`、`cProfile`），把它并行化或算法降复杂度。**这一步的收益通常大于调所有并发参数**。

## 通用：环境变量清单

```bash
export OMP_NUM_THREADS=1          # 多进程时务必设 1，避免线程爆炸
export MKL_NUM_THREADS=1
export OPENBLAS_NUM_THREADS=1
export NUMEXPR_NUM_THREADS=1
export TOKENIZERS_PARALLELISM=false
```

## 验收标准

| 指标 | 通过线 |
|---|---|
| 加速比 | ≥1.3× 且 ≤ Amdahl 上限 |
| 瓶颈资源利用率 | ≥85%（compute/accelerator） |
| 内存峰值 | ≤85% 物理内存 |
| 交互延迟 | 未显著劣化（留核生效） |
