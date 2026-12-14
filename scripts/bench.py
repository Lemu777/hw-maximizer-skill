#!/usr/bin/env python3
"""hw-max bench — 阶梯加压找吞吐饱和点。

两种模式：
  1) 内置基准（默认）：固定工作量的独立进程，测 1/2/4/8… 并发下的吞吐与并行效率。
  2) 强扩展（--cmd）：真实命令模板，{n} 处替换为并发档位，测相对 1 并发的加速比。

用法：
  python3 bench.py
  python3 bench.py --max 32 --json
  python3 bench.py --cmd "make -j{n}" --max 8
"""
import argparse
import json
import subprocess
import sys
import threading
import time

WORKER = (
    "import math,sys\n"
    "n=int(sys.argv[1])\n"
    "s=0.0\n"
    "for i in range(n):\n"
    "    s += math.sqrt(i) * 1.0000001\n"
    "print(f'{s:.6f}')\n"
)


def run_unit(n):
    subprocess.run([sys.executable, "-c", WORKER, str(n)],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)


def timed_round(fn, k):
    """并发跑 k 份 fn，返回墙钟秒数。threading 只用来同时拉起 k 个独立 OS 进程。"""
    t0 = time.perf_counter()
    ths = [threading.Thread(target=fn) for _ in range(k)]
    for t in ths:
        t.start()
    for t in ths:
        t.join()
    return time.perf_counter() - t0


def calibrate(target=0.9):
    """校准单份工作量，使单进程耗时 ≈ target 秒。"""
    n = 300_000
    for _ in range(3):
        t = timed_round(lambda: run_unit(n), 1)
        if t <= 0:
            break
        n = max(50_000, int(n * target / t))
    return n


def ladder(max_jobs):
    ks, k = [], 1
    while k <= max_jobs:
        ks.append(k)
        k *= 2
    if ks[-1] != max_jobs:
        ks.append(max_jobs)
    # 小机器也保证有 1、2 两档可比
    if len(ks) == 1:
        ks = [1]
    return ks


def efficiency_verdict(rows):
    """并行效率跌破 75% 的第一档 → 饱和点在上一档。"""
    sat = None
    for i, r in enumerate(rows):
        if r["efficiency"] < 0.75 and i > 0:
            sat = rows[i - 1]["jobs"]
            break
    if sat is None:
        sat = rows[-1]["jobs"]
    return sat


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--max", type=int, default=0, help="最大并发档位（默认=逻辑核数）")
    ap.add_argument("--cmd", default="", help="真实命令模板，{n} 替换为并发数")
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    logical = 1
    try:
        import os
        logical = os.cpu_count() or 1
    except Exception:
        pass
    max_jobs = args.max or logical

    rows = []
    if args.cmd:
        mode = "strong-scale"
        base = None
        for k in ladder(max_jobs):
            cmd = args.cmd.replace("{n}", str(k))
            t = timed_round(lambda c=cmd: subprocess.run(
                c, shell=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL), k)
            if base is None:
                base = t
            speedup = (base / t) if t > 0 else 0.0
            rows.append({"jobs": k, "wall_s": round(t, 3),
                         "throughput": round(k / t, 4) if t > 0 else 0,
                         "speedup": round(speedup, 2),
                         "efficiency": round(speedup / k, 3) if k else 0})
    else:
        mode = "builtin"
        n = calibrate()
        for k in ladder(max_jobs):
            t = timed_round(lambda: run_unit(n), k)
            tp = k / t if t > 0 else 0
            rows.append({"jobs": k, "wall_s": round(t, 3), "throughput": round(tp, 3),
                         "unit_work": n})
        t1 = rows[0]["throughput"] or 1
        for r in rows:
            r["speedup"] = round(r["throughput"] / t1, 2)
            r["efficiency"] = round(r["speedup"] / r["jobs"], 3)

    sat = efficiency_verdict(rows)
    result = {"mode": mode, "rows": rows, "saturation_jobs": sat,
              "max_jobs": max_jobs, "note": ""}
    if sat == max_jobs:
        result["note"] = "饱和点未探到上限，可加大 --max 继续加压"

    if args.json:
        print(json.dumps(result, ensure_ascii=False, indent=1))
        return

    print(f"mode={mode}  max_jobs={max_jobs}")
    print(f"{'jobs':>5} {'wall_s':>8} {'throughput':>11} {'speedup':>8} {'efficiency':>10}")
    for r in rows:
        print(f"{r['jobs']:>5} {r['wall_s']:>8.3f} {r['throughput']:>11.3f} "
              f"{r['speedup']:>8.2f} {r['efficiency']*100:>9.0f}%")
    print(f"\nsaturation_jobs={sat}   ← 超过此档并发收益为负（抖动区）")
    if result["note"]:
        print(f"note: {result['note']}")


if __name__ == "__main__":
    main()
