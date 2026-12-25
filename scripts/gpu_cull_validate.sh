#!/usr/bin/env bash
# usage: [BIN=program] scripts/gpu_cull_validate.sh [out_dir] [frames]
# Dumps the batch-boundary and 32k single-run scenes with GPU culling off (CPU path) and on, then checks that
# every frame is identical. The GPU-on run also checks its ids against the CPU list (VEIL_GPU_CULL_VALIDATE).
# out_dir defaults to build/gpu_cull and frames to 3. Relative paths start at the repository root.
# Builds and runs build/veil, unless BIN names a program to run instead (on Windows, where `just build` does not work).
set -euo pipefail
cd "$(dirname "$0")/.."
# Settings from the shell must not change what is compared: without shadows, broken shadow culling passes.
unset VEIL_NO_SHADOWS VEIL_LIGHTS VEIL_BENCH_MOVE
out=${1:-build/gpu_cull}
frames=${2:-3}
[[ $frames =~ ^[1-9][0-9]{0,2}$ ]] || { echo "frames must be from 1 to 999, got $frames" >&2; exit 1; }
# A Windows program can't open Git Bash paths such as /tmp/x.
if command -v cygpath >/dev/null; then out=$(cygpath -m "$out"); fi
if [[ -z ${BIN:-} ]]; then
  just build
  BIN=build/veil
fi
mkdir -p "$out"
culls=(false true) # What the log must say for VEIL_GPU_CULL=0 and 1.
for name in cull_batch_boundary cull_32k; do
  for gpu in 0 1; do
    prefix="$out/${name}_gpu$gpu"
    # Images from an earlier run must not pass for this one's.
    rm -f "$prefix"_*.png
    VEIL_SCENE=$name VEIL_GPU_CULL=$gpu VEIL_GPU_CULL_VALIDATE=$gpu VEIL_PARTICLES=0 \
      VEIL_DUMP_FRAME="$prefix:$frames" "$BIN" >"$prefix.log" 2>&1 || {
      echo "$name: $BIN failed with exit code $?, see $prefix.log" >&2
      exit 1
    }
    if grep -q 'VEIL_SCENE: unknown scene' "$prefix.log"; then
      echo "$name: the app does not know this scene, see $prefix.log" >&2
      exit 1
    fi
    grep -q "GPU frustum culling: ${culls[gpu]}" "$prefix.log" || {
      echo "$name: the log does not say 'GPU frustum culling: ${culls[gpu]}', see $prefix.log" >&2
      exit 1
    }
  done
  # The GPU-on run must have validated at least one frame. No frame may report a mismatch, a false negative,
  # or a structural error (wrong batch count, command fields, or candidate layout). Every summary line must read
  # structural=0, and no structural error may be logged.
  log="$out/${name}_gpu1.log"
  summaries=$(grep -c 'GPU culling validation: batches=' "$log" || true)
  [[ ${summaries:-0} -gt 0 ]] || { echo "$name: no GPU culling validation lines in $log" >&2; exit 1; }
  if grep -Eq 'mismatches=[1-9]|false_negatives=[1-9]|structural=[1-9]' "$log"; then
    echo "$name: GPU culling validation reported mismatches or structural errors, see $log" >&2
    exit 1
  fi
  clean=$(grep -c 'GPU culling validation: batches=.* structural=0 (extras' "$log" || true)
  if [[ $clean != "$summaries" ]]; then
    echo "$name: $clean of $summaries validation summaries read structural=0, see $log" >&2
    exit 1
  fi
  if grep -Eq '\[ERROR\].*GPU culling validation' "$log"; then
    echo "$name: GPU culling validation logged an error, see $log" >&2
    exit 1
  fi
  for ((i = 0; i < frames; i++)); do
    f=$(printf "%03d" "$i")
    for gpu in 0 1; do
      prefix="$out/${name}_gpu$gpu"
      [[ -f ${prefix}_$f.png ]] || { echo "$name frame $i: ${prefix}_$f.png is missing, see $prefix.log" >&2; exit 1; }
    done
    cmp "$out/${name}_gpu0_$f.png" "$out/${name}_gpu1_$f.png" || {
      echo "$name frame $i: GPU-on frame differs from GPU-off frame" >&2
      exit 1
    }
    echo "$name frame $i: identical"
  done
done
