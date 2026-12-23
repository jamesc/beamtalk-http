#!/usr/bin/env bash
# Copyright 2026 James Casey
# SPDX-License-Identifier: Apache-2.0
#
# Client load bench (BT-4546), modelled on beamtalk-buccaneer's bench/:
# interleaved rows x rounds against a fresh local server per measurement,
# raw samples to _build/bench/, REPORT.md rendered at the end.
#
#   bench/run.sh                                           # every row, 3 rounds x 5 s
#   bench/run.sh --rounds 1 --duration 1000 --warmup 300 \
#     --rows oneshot-get-c1,persistent-get-c1              # smoke shape
#   bench/run.sh --only h2                                # substring filter on row names
#
# Neither bench nor bench-smoke is part of `just test`; CI runs
# bench-smoke as a non-blocking step. Needs `beamtalk` and python3 on
# PATH.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"

rounds=3
duration=5000
warmup=1000
rows_sel=""
only=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --rounds) rounds="$2"; shift 2 ;;
    --duration) duration="$2"; shift 2 ;;
    --warmup) warmup="$2"; shift 2 ;;
    --rows) rows_sel="$2"; shift 2 ;;
    --only) only="$2"; shift 2 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

# name|mode|workers|streams|duration-ms. One-shot rows stay short:
# loopback churn burns a client ephemeral port per connection and stock
# systems only have ~16k (see README "Port budget").
ALL_ROWS=(
  "oneshot-get-c1|oneshot|1|0|2000"
  "oneshot-get-c5|oneshot|5|0|2000"
  "persistent-get-c1|persistent|1|0|5000"
  "persistent-get-c10|persistent|10|0|5000"
  "persistent-get-c50|persistent|50|0|5000"
  "ppost-echo-64k-c10|ppost|10|0|5000"
  "pbig-1mib-c10|pbig|10|0|5000"
  "h2-multi-c5s10|h2|5|10|5000"
)

ROWS=()
if [[ -n "$rows_sel" ]]; then
  IFS=',' read -ra WANT <<< "$rows_sel"
  for r in "${ALL_ROWS[@]}"; do
    name="${r%%|*}"
    for w in "${WANT[@]}"; do
      [[ "$name" == "$w" ]] && ROWS+=("$r")
    done
  done
else
  for r in "${ALL_ROWS[@]}"; do
    name="${r%%|*}"
    [[ -z "$only" || "$name" == *"$only"* ]] && ROWS+=("$r")
  done
fi
[[ "${#ROWS[@]}" -gt 0 ]] || { echo "no rows selected" >&2; exit 2; }

echo "== building http =="
(cd "$root" && beamtalk build >/dev/null)
echo "== building bench driver =="
(cd "$root/bench/driver" && beamtalk build >/dev/null)

raw="$root/_build/bench/raw-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$raw"

fails=()
round=0
while (( round < rounds )); do
  round=$(( round + 1 ))
  # Rotate row order per round: interleaved backends/rows like buccaneer.
  n="${#ROWS[@]}"
  off=$(( (round - 1) % n ))
  ORDERED=("${ROWS[@]:off}" "${ROWS[@]:0:off}")
  first=1
  for r in "${ORDERED[@]}"; do
    IFS='|' read -r name mode workers streams rowdur <<< "$r"
    # Let TIME_WAIT drain between measurements (see README "Port budget").
    [[ "$first" == "1" ]] && first=0 || sleep 2
    out="$raw/$name.mint.r$round"
    mkdir -p "$out"
    echo "-- $name round $round/$rounds"
    # shellcheck disable=SC2086
    if (cd "$root/bench/driver" && beamtalk run BenchMain main: -- \
        --row "$name" --mode "$mode" --workers "$workers" \
        --duration-ms "$rowdur" --warmup-ms "$warmup" \
        --out "$out" --impl mint --round "$round" \
        --streams "$streams"); then
      :
    else
      echo "!! row failed: $name round $round" >&2
      fails+=("$name round $round")
    fi
  done
done

echo "== report =="
python3 "$root/bench/report.py" "$raw" "$root/_build/bench/REPORT.md"

if (( ${#fails[@]} > 0 )); then
  echo "FAILED ROWS:" >&2
  printf '  %s\n' "${fails[@]}" >&2
  exit 1
fi
echo "all rows ok"
