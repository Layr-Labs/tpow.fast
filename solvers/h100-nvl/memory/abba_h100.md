# H100 ABBA, smoke, and profiling scripts (2026-12-31)

These scripts are for an interactive H100 NVL host or a dedicated non-ranked
H100 job. They are not part of the ranked solver and must not be used to
produce official scores with `TPOW_UNSAFE_NO_SANDBOX` or dev overrides.

## `h100_abba.sh` — true same-session ABBA

```bash
#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
A_SRC="$(readlink -f "$1")"; B_SRC="$(readlink -f "$2")"; ROUNDS="${3:-3}"
NVCC="${NVCC:-$(command -v nvcc || echo /usr/local/cuda/bin/nvcc)}"
LB="$ROOT/leaderboards/h100-nvl.json"; OUT="$ROOT/results/h100-nvl/abba"
mkdir -p "$OUT"; cd "$ROOT"
for side in A B; do
  src_var="${side}_SRC"; src="${!src_var}"
  NVCC="$NVCC" TPOW_BUILD_SANDBOX=required \
    tools/build-solver.sh "$src" sm_90a "$OUT/solver-$side"
done
# Fast smoke: catches hangs and gross stalls before the full runs.
for side in A B; do
  rm -rf "$OUT/smoke-$side"; mkdir -p "$OUT/smoke-$side"
  TPOW_BUILD_SANDBOX=required TPOW_QUIET_WORKER=0 \
    ./target/release/tpow-bench --leaderboard "$LB" \
      --solver "$OUT/solver-$side" --out-dir "$OUT/smoke-$side" \
      --units 8192 --warmup 0 --trials 1 --audit 64 --note "smoke-$side" \
      >"$OUT/smoke-$side.log" 2>&1
  jq -e '.metrics.audit_failures == 0 and .metrics.median_seconds > 0' \
    "$OUT/smoke-$side/score.json" >/dev/null
done
for r in $(seq 1 "$ROUNDS"); do
  for side in A B B A; do
    tag="${side}${r}_$(date +%s)"; d="$OUT/$tag"; mkdir -p "$d"
    TPOW_BUILD_SANDBOX=required TPOW_QUIET_WORKER=1 \
      ./target/release/tpow-bench --leaderboard "$LB" \
        --solver "$OUT/solver-$side" --out-dir "$d" --note "abba-$tag" \
        >"$d.log" 2>&1
    echo "RUN $r $side $(jq -r '.score' "$d/score.json") $tag"
  done
done
```

Run it from the trusted repo root on H100 with the two solver source trees:

```bash
tools/h100_abba.sh /path/to/solver-A /path/to/solver-B 3
```

The full run is intentionally expensive (A/B/B/A with two warmups and five
measured trials per arm). Use the 8192-unit smoke first to reject a branch
that hangs or has an obvious issue-level regression.

## `h100_smoke.sh` — lightweight H100 smoke

```bash
#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
SRC="$(readlink -f "$1")"
OUT="$ROOT/results/h100-nvl/smoke"; rm -rf "$OUT"; mkdir -p "$OUT"; cd "$ROOT"
NVCC="${NVCC:-$(command -v nvcc || echo /usr/local/cuda/bin/nvcc)}" \
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$SRC" sm_90a "$OUT/solver"
TPOW_BUILD_SANDBOX=required TPOW_QUIET_WORKER=0 \
  ./target/release/tpow-bench --leaderboard leaderboards/h100-nvl.json \
    --solver "$OUT/solver" --out-dir "$OUT" \
    --units 8192 --warmup 0 --trials 1 --audit 64 --note smoke \
    >"$OUT/smoke.log" 2>&1
jq '{score, audit_failures: .metrics.audit_failures,
     median_seconds: .metrics.median_seconds}' "$OUT/score.json"
```

## `h100_profile.sh` — unofficial ncu/nsys profile

```bash
#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd -P)"
SRC="$(readlink -f "$1")"; UNITS="${2:-8192}"
OUT="$ROOT/results/h100-nvl/profile"; rm -rf "$OUT"; mkdir -p "$OUT"; cd "$ROOT"
NVCC="${NVCC:-$(command -v nvcc || echo /usr/local/cuda/bin/nvcc)}" \
TPOW_BUILD_SANDBOX=required tools/build-solver.sh "$SRC" sm_90a "$OUT/solver"
# local-gpu + unsafe no-sandbox is for profiling only; never a ranked run.
if command -v nsys >/dev/null 2>&1; then
  nsys profile --sample=none --cpuctxsw=none --trace=cuda \
    --force-overwrite=true -o "$OUT/nsys" \
    env TPOW_UNSAFE_NO_SANDBOX=1 TPOW_ALLOW_FORK=1 TPOW_QUIET_WORKER=0 \
    ./target/release/tpow-bench --leaderboard leaderboards/local-gpu.json \
      --solver "$OUT/solver" --out-dir "$OUT/nsys-run" \
      --units "$UNITS" --warmup 0 --trials 1 --audit 64 --note nsys \
      >"$OUT/nsys.log" 2>&1 || true
  nsys stats --report cuda_gpu_kern_sum,cuda_gpu_mem_time_sum,cuda_api_sum \
    "$OUT/nsys.nsys-rep" >"$OUT/nsys-stats.txt" 2>&1 || true
fi
if command -v ncu >/dev/null 2>&1; then
  ncu --target-processes all --set detailed --force-overwrite -o "$OUT/ncu" \
    env TPOW_UNSAFE_NO_SANDBOX=1 TPOW_ALLOW_FORK=1 TPOW_QUIET_WORKER=0 \
    ./target/release/tpow-bench --leaderboard leaderboards/local-gpu.json \
      --solver "$OUT/solver" --out-dir "$OUT/ncu-run" \
      --units "$UNITS" --warmup 0 --trials 1 --audit 64 --note ncu \
      >"$OUT/ncu.log" 2>&1 || true
  ncu --import "$OUT/ncu.ncu-rep" --page raw --csv >"$OUT/ncu-raw.csv" 2>&1 || true
fi
```

Nsight Compute may return `ERR_NVGPUCTRPERM` unless the host permits GPU
performance counters; prior H100 SXM notes recorded that error. Nsight Systems
worked on H100 NVL hosts in prior notes.
