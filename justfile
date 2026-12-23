set shell := ["bash", "-eu", "-o", "pipefail", "-c"]
set windows-shell := ["sh", "-eu", "-c"]

check_flags := "-collection:shared=shared -collection:veil=src -custom-attribute:shader_shared"
# macOS has no $ORIGIN; @executable_path is its name for the binary's folder.
binary_dir := if os() == "macos" { "@executable_path" } else { "$ORIGIN" }
build_flags := check_flags + " -extra-linker-flags:'-rpath " + binary_dir + "/../shared/odin-slang/slang/lib'"
debug_flags := "-debug -sanitize:address"
release_flags := "-o:speed -define:VEIL_VALIDATION=false"

# Every check this computer can run. It must say "ready" before a change is called ready
check *args:
    ./check.sh {{args}}

build: prepare
    odin build src {{build_flags}} -out:build/veil

build-debug: prepare
    odin build src {{build_flags}} {{debug_flags}} -out:build/veil-debug

build-release: prepare
    odin build src {{build_flags}} {{release_flags}} -out:build/veil-release

run *args: build
    ./build/veil {{args}}

debug *args: build-debug
    bash tools/run-debug.sh ./build/veil-debug {{args}}

release *args: build-release
    ./build/veil-release {{args}}

typecheck:
    odin check src {{check_flags}}

# Fails on unused imports and variables. -debug, so imports used only under ODIN_DEBUG count.
vet:
    odin check src {{check_flags}} -debug -vet-unused
    odin check tools/frame_checks {{check_flags}} -debug -vet-unused

# Format sources, excluding vendored and generated files.
format:
    rg --files src tools -g '*.odin' -g '!*_generated.odin' | xargs -n1 odinfmt -w

clean:
    rm -rf build

# Generate ctags for Odin's core and vendor plus this project.
tags:
    odin-tags --output-path tags "$(odin root)/core" "$(odin root)/vendor" src shared

[private]
prepare: gpu-types vma slang-glslang vendor-libs-check
    @mkdir -p build

# Regenerate shaders/types.slang and the layout asserts from the @(shader_shared) declarations.
# Runs every build: the tool only rewrites files whose contents change.
gpu-types: gpu-types-tool
    ./build/gpu_types_gen

# Fails when the generated GPU types are stale.
gpu-types-check: gpu-types-tool
    ./build/gpu_types_gen --check

# Bake the offline shaders (shader_bake's table) to the committed SPIR-V beside their packages.
shaders: gpu-types slang-glslang
    odin build tools/shader_bake {{build_flags}} -out:build/shader_bake
    ./build/shader_bake

# Fails when the committed SPIR-V is stale.
shaders-check: gpu-types-check slang-glslang
    odin build tools/shader_bake {{build_flags}} -out:build/shader_bake
    ./build/shader_bake --check

# The GPU backend must not know engine or scene types: it imports only core, base, vendor, shared and handles.
backend-imports-check:
    #!/usr/bin/env bash
    set -euo pipefail
    imports=$(rg -on '^\s*import\b[^"]*"[^"]*"' src/graphics/backend -g '*.odin')
    bad=$(rg -v '"(core|base|vendor|shared):|"\.\./\.\./handles"' <<<"$imports" || true)
    [ -z "$bad" ] || { echo "$bad"; echo "src/graphics/backend may import only core, base, vendor, shared and handles" >&2; exit 1; }

# Fails on chained literal indexing like m[1][3]. On an Odin matrix that is column 1, row 3; write m[r, c].
matrix-index-check:
    @rg --version >/dev/null
    @! rg -n '\w\[[0-3]\]\[[0-3]\]' src -g '*.odin' -g '!*_generated.odin'

[private]
gpu-types-tool:
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p build
    tool=build/gpu_types_gen
    stale=0
    [ -x "$tool" ] || stale=1
    for f in tools/gpu_types_gen/*.odin; do [ "$f" -nt "$tool" ] && stale=1; done
    [ "$stale" = 0 ] || odin build tools/gpu_types_gen -out:"$tool"

# Odin updates can ship a new vendor:cgltf binding without rebuilding the prebuilt library, and the
# mismatched struct layouts crash glTF loading. Fail early instead.
[private]
vendor-libs-check:
    #!/usr/bin/env bash
    set -euo pipefail
    dir="$(odin root)/vendor/cgltf"
    lib="$dir/lib/cgltf.a"
    [ "$(uname -s)" = Darwin ] && lib="$dir/lib/darwin/cgltf.a"
    [ -f "$lib" ] || exit 0
    if [ "$dir/src/cgltf.h" -nt "$lib" ]; then
        echo "error: $lib is older than its header; rebuild it: bash $dir/src/build_cgltf.sh" >&2
        exit 1
    fi

# Fetch spirv-opt once, matching the vendored Slang release.
slang-glslang:
    #!/usr/bin/env bash
    set -euo pipefail
    lib_dir=shared/odin-slang/slang/lib
    release=https://github.com/shader-slang/slang/releases/download/v2025.16.1
    case $(uname -s) in
    Darwin) lib=libslang-glslang.dylib member=./lib/libslang-glslang.dylib strip=2
        asset=slang-2025.16.1-macos-$(uname -m | sed s/arm64/aarch64/).tar.gz ;;
    *) lib=libslang-glslang.so member=lib/libslang-glslang.so strip=1
        asset=slang-2025.16.1-linux-x86_64.tar.gz ;;
    esac
    [ -f "$lib_dir/$lib" ] && exit 0
    # Moved into place only when complete, so an interrupted download is fetched again.
    tmp=$(mktemp -d "$lib_dir/tmp.XXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    curl -fsSL "$release/$asset" | tar xz -C "$tmp" --strip-components=$strip "$member"
    mv "$tmp/$lib" "$lib_dir/$lib"

# Build VulkanMemoryAllocator once, as the static library shared/odin-vma links.
vma:
    #!/usr/bin/env bash
    set -euo pipefail
    cd shared/odin-vma
    case $(uname -s) in Darwin) os=macosx ;; *) os=linux ;; esac
    case $(uname -m) in arm64 | aarch64) arch=ARM64 ;; *) arch=x86_64 ;; esac
    lib=libvma_${os}_${arch}.a
    [ -f "$lib" ] && exit 0
    # What premake5.lua builds, without premake: its flags call fails on current premake.
    mkdir -p build/deps
    [ -d build/deps/vma ] || git clone -q --depth 1 -b v3.3.0 https://github.com/GPUOpen-LibrariesAndSDKs/VulkanMemoryAllocator.git build/deps/vma
    [ -d build/deps/vulkan_headers ] || git clone -q --depth 1 -b v1.4.337 https://github.com/KhronosGroup/Vulkan-Headers.git build/deps/vulkan_headers
    printf '#define VMA_VULKAN_VERSION 1004000\n#define VMA_STATIC_VULKAN_FUNCTIONS 0\n#define VMA_DYNAMIC_VULKAN_FUNCTIONS 0\n#define VMA_IMPLEMENTATION\n#include "vk_mem_alloc.h"\n' >build/vk_mem_alloc.cpp
    c++ -std=c++17 -O2 -DNDEBUG -fPIC -fno-rtti -w -Ibuild/deps/vma/include -Ibuild/deps/vulkan_headers/include -c build/vk_mem_alloc.cpp -o build/vk_mem_alloc.o
    ar rcs "$lib" build/vk_mem_alloc.o

# Build kb_text_shape, the text shaper, as the static library shared/kb_text_shape links.
kb:
    #!/usr/bin/env bash
    set -euo pipefail
    lib=shared/kb_text_shape/lib/kb_text_shape.a
    [ "$lib" -nt shared/kb_text_shape/kb_text_shape.h ] && exit 0
    mkdir -p build "$(dirname "$lib")"
    printf '#include <stdint.h>\n#include <string.h>\n#define KB_TEXT_SHAPE_NO_CRT\n#define KB_TEXT_SHAPE_IMPLEMENTATION\n#include "kb_text_shape.h"\n' >build/kb_text_shape.c
    cc -O2 -fPIC -w -Ishared/kb_text_shape -c build/kb_text_shape.c -o build/kb_text_shape.o
    rm -f "$lib"
    ar rcs "$lib" build/kb_text_shape.o

# Run the @(test) procs in src (game logic: world, entities, app).
test: prepare
    odin test src {{build_flags}} -out:build/veil-test

# Exercise the CPU frame build without creating a window or GPU device.
frame-checks: prepare
    odin build tools/frame_checks {{build_flags}} -out:build/frame-checks
    ./build/frame-checks

# Check the 2D renderer off-screen on this computer's GPU; PNGs go to build/probe_draw. Linux only.
probe-draw *args: vma kb
    mkdir -p build
    odin build tools/probe_draw {{check_flags}} -vet-unused -vet-packages:probe_draw -out:build/probe_draw.bin
    ./build/probe_draw.bin {{args}}

# Open the Wayland probe window: -animate keeps a spinner turning, -log prints events and frames. Linux only.
probe-wayland *args: probe-wayland-build
    ./build/probe_wayland {{args}}

[private]
probe-wayland-build: vma kb
    mkdir -p build
    odin build tools/probe_wayland {{check_flags}} -vet-unused -vet-packages:probe_wayland,platform -out:build/probe_wayland

# Regenerate the Wayland bindings in shared/odin-wayland from its protocols/*.xml. Linux only.
wayland out="shared/odin-wayland":
    #!/usr/bin/env bash
    set -euo pipefail
    mkdir -p build
    odin build shared/odin-wayland/scanner -out:build/wayland_scanner
    # Only one file per package may define the libwayland names, so later files pass -dont-emit-libwayland.
    generate() {
        mkdir -p "$(dirname "{{out}}/$2")"
        ./build/wayland_scanner "shared/odin-wayland/protocols/$1.xml" "{{out}}/$2.odin" "$3" "${@:4}" >/dev/null
        [ -s "{{out}}/$2.odin" ] || { echo "the scanner wrote no $2.odin" >&2; exit 1; }
    }
    generate wayland wayland wayland
    generate xdg-shell xdg/shell xdg
    generate xdg-decoration-unstable-v1 xdg/decoration-unstable-v1 xdg -dont-emit-libwayland
    generate viewporter wp/viewporter wp
    generate fractional-scale-v1 wp/fractional-scale-v1 wp -dont-emit-libwayland
    generate tablet-v2 wp/tablet-v2 wp -dont-emit-libwayland
    generate cursor-shape-v1 wp/cursor-shape-v1 wp -dont-emit-libwayland
    generate text-input-unstable-v3 wp/text-input-unstable-v3 wp -dont-emit-libwayland
    generate wlr-layer-shell-unstable-v1 wlr/layer-shell-unstable-v1 wlr
    generate ext-session-lock-v1 ext/session-lock-v1 ext

# Fails when the committed Wayland bindings are stale.
wayland-check:
    #!/usr/bin/env bash
    set -euo pipefail
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    just wayland "$tmp"
    diff -rq -x scanner -x protocols -x util.odin -x LICENSE -x README.md "$tmp" shared/odin-wayland ||
        { echo "shared/odin-wayland is stale: run just wayland" >&2; exit 1; }

# List the compositor's globals, with the version each one binds at. Linux only.
wayland-globals: wayland-globals-build
    ./build/wayland_globals

[private]
wayland-globals-build:
    mkdir -p build
    odin build tools/wayland_globals {{check_flags}} -vet-unused -vet-packages:main -out:build/wayland_globals
