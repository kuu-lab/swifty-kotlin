#!/usr/bin/env bash
set -uo pipefail

sample() {
  while true; do
    now="$(date -u +%T)"
    echo "[mem $now] $(awk '/^(MemAvailable|SwapTotal|SwapFree):/{printf "%s%dMB ", $1, $2/1024}' /proc/meminfo)"
    ps -eo pid=,rss=,nlwp=,etimes=,comm= --sort=-rss | head -3 |
      awk -v now="$now" '{printf "[rss %s] pid=%s %dMB threads=%s age=%ss %s\n", now, $1, $2/1024, $3, $4, $5}'
    sleep "${MEMORY_SAMPLE_INTERVAL:-10}"
  done
}

sample &
sampler=$!
trap 'kill "$sampler" 2>/dev/null' EXIT
"$@"
