#!/bin/sh
# probe.sh — 硬件画像与并行度建议
# 用法: sh probe.sh [--json]
set -u
json=0
[ "${1:-}" = "--json" ] && json=1

# ---------- CPU ----------
logical=$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc 2>/dev/null || echo 1)
case "$logical" in ''|*[!0-9]*) logical=1 ;; esac

if [ -r /proc/cpuinfo ]; then
  physical=$(awk -F: '
    /^physical id/{gsub(/ /,"",$2); pid=$2}
    /^core id/{gsub(/ /,"",$2); print pid":"$2}
  ' /proc/cpuinfo | sort -u | wc -l | tr -d ' ')
  model=$(awk -F: '/^model name/{gsub(/^ +/,"",$2); print $2; exit}' /proc/cpuinfo)
  mhz=$(awk -F: '/^cpu MHz/{gsub(/ /,"",$2); printf "%d", $2; exit}' /proc/cpuinfo)
  cpu_vendor=$(awk -F: '/^vendor_id/{gsub(/^ +/,"",$2); print $2; exit}' /proc/cpuinfo)
else
  physical=$(sysctl -n hw.physicalcpu 2>/dev/null || echo "$logical")
  model=$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo unknown)
  mhz=0
  cpu_vendor=$(uname -m)
fi
case "${physical:-}" in ''|*[!0-9]*|0) physical=$logical ;; esac
[ -n "${model:-}" ] || model=unknown

# 超线程：逻辑显著多于物理
[ "$logical" -gt "$physical" ] && sib=on || sib=off

# ---------- NUMA ----------
numa=1
if [ -r /sys/devices/system/node/online ]; then
  n=$(cat /sys/devices/system/node/online 2>/dev/null)
  case "$n" in
    *-*) _hi=${n##*-}; _lo=${n%%-*}; numa=$((_hi - _lo + 1)) ;;
    *,*) numa=$(printf '%s' "$n" | awk -F, '{print NF}') ;;
    '') numa=1 ;;
    *) numa=1 ;;
  esac
fi

# ---------- 内存 ----------
if [ -r /proc/meminfo ]; then
  mem_kb=$(awk '/^MemTotal:/{print $2; exit}' /proc/meminfo)
  mem_gb=$(( ${mem_kb:-0} / 1024 / 1024 ))
else
  mem_b=$(sysctl -n hw.memsize 2>/dev/null || echo 0)
  mem_gb=$(( ${mem_b:-0} / 1024 / 1024 / 1024 ))
fi
[ "$mem_gb" -gt 0 ] 2>/dev/null || mem_gb=0
swap_gb=0
if [ -r /proc/meminfo ]; then
  swap_kb=$(awk '/^SwapTotal:/{print $2; exit}' /proc/meminfo)
  swap_gb=$(( ${swap_kb:-0} / 1024 / 1024 ))
fi

# ---------- GPU ----------
gpu_name=""; gpu_vram_mb=0; gpu_count=0; gpu_backend=none
if command -v nvidia-smi >/dev/null 2>&1; then
  out=$(nvidia-smi --query-gpu=name,memory.total --format=csv,noheader,nounits 2>/dev/null)
  if [ -n "$out" ]; then
    gpu_backend=cuda
    gpu_count=$(printf '%s\n' "$out" | wc -l | tr -d ' ')
    gpu_name=$(printf '%s\n' "$out" | head -1 | awk -F, '{gsub(/^ +| +$/,"",$1); print $1}')
    gpu_vram_mb=$(printf '%s\n' "$out" | awk -F, '{gsub(/ /,"",$2); s+=$2} END{printf "%d", s}')
  fi
elif command -v rocm-smi >/dev/null 2>&1; then
  gpu_backend=rocm
  gpu_count=$(rocm-smi --showid 2>/dev/null | grep -c '^GPU' || echo 1)
  gpu_vram_mb=$(rocm-smi --showmeminfo vram 2>/dev/null | awk -F: '/Total/{gsub(/[^0-9]/,"",$2); s+=$2} END{printf "%d", s/1024/1024}')
else
  if command -v system_profiler >/dev/null 2>&1; then
    if system_profiler SPDisplaysDataType 2>/dev/null | grep -qi 'Apple M'; then
      gpu_backend=metal
      gpu_name=$(system_profiler SPDisplaysDataType 2>/dev/null | awk -F: '/Chipset Model/{gsub(/^ +/,"",$2); print $2; exit}')
      gpu_count=1
    fi
  fi
fi
[ -n "$gpu_name" ] || gpu_name=none

# ---------- 磁盘类型 ----------
disk=unknown
if [ -r /sys/block ]; then
  # 只看真实块设备：跳过 loop/ram/zram/dm 等虚拟设备
  for d in /sys/block/*/queue/rotational; do
    [ -r "$d" ] || continue
    dev=$(basename "$(dirname "$(dirname "$d")")")
    case "$dev" in loop*|ram*|zram*|dm-*|sr*) continue ;; esac
    case "$(cat "$d" 2>/dev/null)" in
      0) disk=ssd ;;
      1) disk=hdd ;;
    esac
    [ "$disk" != unknown ] && break
  done
fi
[ "$disk" = unknown ] && [ "$(uname -s)" = Darwin ] && disk=ssd

# ---------- 并行度建议 ----------
# compute: 物理核（留 1 核给系统）；io: 逻辑核×3（上限 128）；mem: 物理/2 但至少 2
cpu_jobs=$physical; [ "$cpu_jobs" -gt 2 ] && cpu_jobs=$((cpu_jobs - 1))
io_jobs=$((logical * 3)); [ "$io_jobs" -gt 128 ] && io_jobs=128
mem_jobs=$((physical / 2)); [ "$mem_jobs" -lt 2 ] && mem_jobs=2
# gpu 实例数：按 3GB/实例粗估
if [ "$gpu_vram_mb" -gt 0 ] 2>/dev/null; then
  gpu_inst=$((gpu_vram_mb / 3072)); [ "$gpu_inst" -lt 1 ] && gpu_inst=1
else
  gpu_inst=0
fi

if [ "$json" = 1 ]; then
  cat <<EOF
{"cpu":{"model":"$model","vendor":"$cpu_vendor","logical":$logical,"physical":$physical,"hyperthread":"$sib","mhz":${mhz:-0},"numa_nodes":$numa},
 "mem":{"total_gb":$mem_gb,"swap_gb":$swap_gb},
 "gpu":{"backend":"$gpu_backend","name":"$gpu_name","count":$gpu_count,"vram_mb":$gpu_vram_mb},
 "disk":"$disk",
 "recommend":{"cpu_jobs":$cpu_jobs,"io_jobs":$io_jobs,"mem_jobs":$mem_jobs,"gpu_instances":$gpu_inst}}
EOF
else
  cat <<EOF
cpu_model=$model
cpu_vendor=$cpu_vendor
cpu_logical=$logical
cpu_physical=$physical
cpu_hyperthread=$sib
cpu_mhz=${mhz:-0}
numa_nodes=$numa
mem_total_gb=$mem_gb
swap_gb=$swap_gb
gpu_backend=$gpu_backend
gpu_name=$gpu_name
gpu_count=$gpu_count
gpu_vram_mb=$gpu_vram_mb
disk=$disk
recommend_cpu_jobs=$cpu_jobs
recommend_io_jobs=$io_jobs
recommend_mem_jobs=$mem_jobs
recommend_gpu_instances=$gpu_inst
EOF
fi
