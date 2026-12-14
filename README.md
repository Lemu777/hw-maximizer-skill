# hw-maximizer

> **Squeeze every drop of hardware, waste zero compute.** An agent skill that profiles the host, identifies the real bottleneck, applies the right saturation recipe, and proves the speedup with measured numbers — instead of blindly spawning more threads.

## The core idea

"Full utilization" is **not** pinning every core at 100%. It is making the **bottleneck resource saturated** while non-bottleneck resources never queue. Throwing more workers at an already-saturated resource is negative work: context switching, lock contention, and bandwidth fights make it slower. Amdahl's law sets the ceiling — find it first, then feed that specific resource.

| Bottleneck | Symptom | Saturation recipe | Parallelism |
|---|---|---|---|
| **compute-bound** | one core at 100% | multiprocessing, `make -j`, vectorization | = **physical cores** |
| **memory-bound** | CPU 40–70%, more workers don't help | columnar data, chunking, NUMA-local, fewer bigger workers | **fewer**, not more |
| **IO-bound** | CPU idle, iowait high | async prefetch, batch merge, aria2 | logical × 2–4 |
| **accelerator-bound** | GPU util < 50% | offload big blocks, stream overlap, fit batch to VRAM | by VRAM |
| **serial-bound** | speedup ≪ core count | profile and parallelize/remove the serial section | parallelism can't help |

## What's inside

```
hw-maximizer/
├── SKILL.md                       # protocol: F0–F5 workflow, guardrails, Amdahl
├── scripts/probe.sh               # hardware profile (CPU topology/NUMA/RAM/GPU/disk)
├── scripts/bench.py               # ladder load test → measured saturation point
├── references/recipes.md          # per-bottleneck recipes (Python/compile/IO/ML/data)
├── templates/capacity-report.md   # before/after report template
├── README.zh-CN.md
└── LICENSE                        # MIT
```

## Quick start

```bash
sh scripts/probe.sh                  # who am I running on?
python3 scripts/bench.py             # where do I actually saturate?
```

`probe.sh` output on a small container:

```
cpu_logical=2   cpu_physical=1   cpu_hyperthread=on
mem_total_gb=3  gpu_backend=none  disk=ssd
recommend_cpu_jobs=1  recommend_io_jobs=6
```

`bench.py` — ladder concurrency, throughput and parallel efficiency:

```
 jobs   wall_s  throughput  speedup efficiency
    1    0.896       1.116     1.00       100%
    2    1.701       1.176     1.05        52%

saturation_jobs=1   ← beyond this, extra concurrency is negative work
```

**52% efficiency at 2 jobs is the whole point**: on this 1-physical-core box, spawning 8 workers would look busy and deliver nothing. The tool refuses to let you waste compute.

### Real workload (strong scaling)

```bash
python3 scripts/bench.py --cmd "make -j{n}" --max 16
python3 scripts/bench.py --cmd "xargs -P {n} ..." --max 16
python3 scripts/bench.py --json      # machine-readable
```

## Workflow (F0 → F5)

1. **F0 Profile** — `probe.sh`: logical/physical cores, hyperthreading, NUMA nodes, RAM, GPU model+VRAM, disk type, suggested parallelism.
2. **F1 Diagnose** — 30 s load sample (`top` / `nvidia-smi dmon` / `iostat`). Whichever resource hits 100% first *is* the bottleneck.
3. **F2 Recipe** — pick from `references/recipes.md`.
4. **F3 Ladder test** — mandatory. Find the saturation point; never guess a parallelism number.
5. **F4 Verify** — before/after wall clock, throughput, utilization. Speedup must be explainable (≤ Amdahl). ≥1.3× to keep it; otherwise "bottleneck identified, no gain" is a valid outcome.
6. **F5 Guardrails** — reserve 1–2 cores for the system, RAM peak ≤85%, keep a baseline command for one-key rollback, run long jobs in background with sampling.

## Amdahl, quantified

If 30% of your runtime is a serial single-threaded parse, no number of cores gets you past **3.3×**. Parallelizing or removing that serial section beats every concurrency knob you can tune. `bench.py` tells you where the ceiling actually landed.

## Guardrails

1. **No measurement, no claim** — "should be faster" is not an answer
2. Never exceed the measured saturation point
3. No system-level tweaks (no scheduler changes, no frequency locking, no overclocking, no killing other processes) — only optimize inside your own process
4. GPU: check free VRAM before allocating; degrade batch size rather than gamble on OOM
5. Shared dev machines / laptops on battery: leave headroom unless the user explicitly asks for full load
6. Everything reversible: record the original command and parameters

## Pairs well with

- [miraagent-subagent](https://github.com/Lemu777/MiraAgent) — saturate the local GPU for free inference, save paid API tokens
- [swarm-orchestrator-skill](https://github.com/Lemu777/swarm-orchestrator-skill) — set swarm concurrency from the *measured* saturation point, not a guess
- [autopilot-skill](https://github.com/Lemu777/autopilot-skill) — crash-resume so an OOM mid-run doesn't lose the work

## License

MIT
