#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

case $(uname -s) in
MINGW* | MSYS*) system=windows stages=(ui) not_here="the 3D renderer" ;;
Darwin) system=mac stages=(renderer ui_core) not_here="the Windows UI library and the baked draw2d.spv" ;;
*) system=linux stages=(renderer "ui_core wayland probe_draw windows_types") not_here="running the Windows UI library, and the macOS build" ;;
esac

flags="-collection:shared=shared -collection:veil=src -custom-attribute:shader_shared"

ui() {
    local vma=shared/odin-vma/vma_windows_x86_64.lib
    [ -e $vma ] || cp "$main/$vma" $vma
    mkdir -p build
    # The tools fail without the validation layer. A shell that doesn't set its folder gets the last one that was set.
    if [ -n "${VK_ADD_LAYER_PATH-}" ]; then
        echo "$VK_ADD_LAYER_PATH" >"$passes/layer-path"
    elif [ -e "$passes/layer-path" ]; then
        export VK_ADD_LAYER_PATH=$(<"$passes/layer-path")
    fi
    # The gallery imports every UI package, so one build holds all their tests.
    odin test tools/gallery $flags -all-packages -out:build/t_all.exe
    odin test src/shadercache $flags -out:build/t_shadercache.exe
    # No -o:speed: those builds take far longer than the runs, and the frame time limits hold without it.
    local tool
    for tool in gallery probe_draw probe_text probe_glyphs; do odin build tools/$tool $flags -out:build/$tool.exe; done
    ./build/gallery.exe --check
    for tool in probe_draw probe_text probe_glyphs; do ./build/$tool.exe; done
}

# The packages that build everywhere. The package name is added to the tests that print SKIPPED.
ui_core() {
    mkdir -p build
    for package in draw input platform shadercache text ui uitest; do
        odin test src/$package $flags -out:build/t_$package 2>&1 | sed "s/SKIPPED /SKIPPED $package./"
    done
}

renderer() {
    just renderer
}

wayland() {
    # Builds the tools, which compile every binding and the window layer, but doesn't run them: that needs a compositor.
    just wayland-globals-build probe-wayland-build session-lock-build
}

# Type-checks what Windows builds, so a shared change that breaks it fails here too.
windows_types() {
    for package in draw input platform shadercache text ui uitest; do
        odin check src/$package $flags -target:windows_amd64 -no-entry-point
    done
    for tool in gallery probe_draw probe_text probe_glyphs probe_window probe_present; do
        odin check tools/$tool $flags -target:windows_amd64
    done
}

# Renders off-screen: needs a GPU and the Vulkan validation layer, but no compositor.
probe_draw() {
    just probe-draw
}

common=$(git rev-parse --path-format=absolute --git-common-dir)
main=$(dirname "$common")
passes=$common/passed
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$passes"

files_now() {
    cp "$(git rev-parse --path-format=absolute --git-path index)" "$tmp/index" &&
        GIT_INDEX_FILE=$tmp/index git add -A &&
        GIT_INDEX_FILE=$tmp/index git write-tree
}

# A pass must not outlive what a build reads from outside the commit: Odin, and the bindings generated from the
# system's Wayland protocol files.
toolchain() {
    odin version && { [ $system != linux ] || cat shared/odin-wayland/{wayland.odin,{xdg,wp,wlr,ext}/*.odin}; }
}

pass_for() {
    local files key
    files=$(git ls-tree -r "$1") || return
    key=$({ grep -v '\.md$' <<<"$files" && toolchain; } | git hash-object --stdin) || return
    echo "$passes/$system-$key"
}

# Before any key: the bindings must be the ones this system's protocol files give now.
[ $system != linux ] || just wayland

if [ "${1-}" = passed ]; then
    pass=$(pass_for "${2:-HEAD}")
    [ -e "$pass" ] && exit
    echo "$(git rev-parse --short "${2:-HEAD}") has not passed on this computer. Run: just check" >&2
    exit 1
fi

git config core.hooksPath hooks

lock=${TMPDIR:-/tmp}/just-check.lock
until mkdir "$lock" 2>/dev/null; do
    holder=$(cat "$lock/pid" 2>/dev/null || { sleep 2; cat "$lock/pid" 2>/dev/null; } || echo gone)
    if ! kill -0 "$holder" 2>/dev/null; then
        rm -rf "$lock"
    else
        echo "waiting for another check on this computer"
        sleep 5
    fi
done
echo $$ >"$lock/pid"
trap 'rm -rf "$tmp" "$lock"' EXIT

skipped=${not_here:+. Not checked here: $not_here}
tree=$(files_now)
pass=$(pass_for "$tree")
if [ -e "$pass" ]; then
    grep '^SKIPPED' "$pass" || true
    echo "ready: these files already passed on this computer$skipped"
    exit
fi

# Parts that run side by side all need it, and must not build it at the same time.
[ $system = windows ] || just vma

logs=$passes/logs
mkdir -p "$logs"
failed=0
for stage in "${stages[@]}"; do
    running=()
    for part in $stage; do
        (
            started=$SECONDS
            "$part" >"$logs/$part.log" 2>&1 &
            if wait $!; then
                echo "pass $part $((SECONDS - started))s"
            else
                tail -n 30 "$logs/$part.log"
                echo "FAIL $part $((SECONDS - started))s, full log: $logs/$part.log"
                exit 1
            fi
        ) &
        running+=($!)
    done
    for job in "${running[@]}"; do wait "$job" || failed=1; done
done
[ $failed = 0 ] || exit 1

tree=$(files_now)
after=$(pass_for "$tree")
[ "$after" = "$pass" ] || { echo "FAIL: files changed during the check, run it again"; exit 1; }
for stage in "${stages[@]}"; do
    for part in $stage; do sed -n 's/.*\(SKIPPED .*\)/\1/p' "$logs/$part.log"; done
done | sort >"$tmp/skipped"
cat "$tmp/skipped"
{ date; cat "$tmp/skipped"; } >"$pass"
echo "ready in ${SECONDS}s$skipped"
