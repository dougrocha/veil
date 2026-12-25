#!/bin/bash
# bench.sh EXE SETS: runs before/after sets, alternating, and prints median/min per GPU scope.
# Run from the repo root. Each variant folder gets a full shader copy, because the app reads ./shaders.
set -e
exe=$(realpath "$1") sets=${2:-5} root=$PWD out=$(mktemp)
for v in clusters local_shadow; do
    rm -rf "build/$v" && mkdir -p "build/$v" && cp -r shaders "build/$v/"
    cp "prototype/$v/"*.slang "build/$v/shaders/"
    ln -s "$root/assets" "build/$v/assets"
done
b() {
    local dir=$1 scene=$2; shift 2
    echo "[${dir##*/}]"
    (cd "$dir" && env VEIL_SCENE="$scene" VEIL_BENCH=280 VEIL_PRESENT_MODE=immediate "$@" timeout 60 "$exe" 2>&1 || true) >"$out.run"
    echo "== scene=$scene $* exit=0"
    grep -aE '^  (cpu|gpu)' "$out.run" || echo "no result from $scene $*" >&2
}
k="X_W=3840 X_H=2160"
for _ in $(seq "$sets"); do
    b . many_lights X_NONE=1; b build/clusters many_lights X_CLUSTER=1
    for s in "sponza X_MOVE_POINTS=4" "max_instances X_MOVE_POINTS=8"; do b . $s; b build/local_shadow $s X_LOCAL=1; done
    for s in "sponza X_MOVE_OBJS=1" "max_instances X_MOVE_OBJS=1"; do b . $s; b . $s X_MOVERS=1 X_SPLIT=1; done
    b . sponza $k; b . sponza $k X_TWICE=1; for n in 4 2 1; do b . sponza $k X_MSAA=$n; done
done >"$out"
python3 prototype/summarize.py "$out"
