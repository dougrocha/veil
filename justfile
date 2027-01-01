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
    odin build src/app {{build_flags}} -out:build/veil

build-debug: prepare
    odin build src/app {{build_flags}} {{debug_flags}} -out:build/veil-debug

build-release: prepare
    odin build src/app {{build_flags}} {{release_flags}} -out:build/veil-release

run *args: build
    ./build/veil {{args}}

debug *args: build-debug
    bash tools/run-debug.sh ./build/veil-debug {{args}}

release *args: build-release
    ./build/veil-release {{args}}

typecheck:
    odin check src/app {{check_flags}}

# Fails on unused imports and variables. -debug, so imports used only under ODIN_DEBUG count.
vet:
    odin check src/app {{check_flags}} -debug -vet-unused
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
prepare: gpu-types vma basisu slang-glslang vendor-libs-check
    @mkdir -p build

# Every check of the renderer, side by side. gpu-types-check comes first: prepare rewrites stale GPU types, which
# would hide them from it, and nothing may read them while they change.
renderer: gpu-types-check prepare renderer-parts

[parallel]
[private]
renderer-parts: vet matrix-index-check backend-imports-check shaders-check test shaderc-test frame-checks

# Regenerate shaders/types.slang and the layout asserts from the @(shader_shared) declarations.
# Runs every build: the tool only rewrites files whose contents change.
gpu-types: gpu-types-tool
    ./build/gpu_types_gen

# Fails when the generated GPU types are stale.
gpu-types-check: gpu-types-tool
    ./build/gpu_types_gen --check

# Bake the offline shaders (shader_bake's table) to the committed SPIR-V beside their packages.
shaders: gpu-types slang-glslang vma basisu
    odin build tools/shader_bake {{build_flags}} -out:build/shader_bake
    ./build/shader_bake

# Fails when the committed SPIR-V is stale, or a shader the app compiles at startup doesn't compile.
shaders-check: gpu-types-check slang-glslang vma basisu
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

[doc('Build the BC7 encoder of basis_universal, as the static library shared/basisu links.')]
basisu:
    #!/usr/bin/env bash
    set -euo pipefail
    cd shared/basisu
    case $(uname -s) in Darwin) os=macosx ;; MINGW* | MSYS*) os=windows ;; *) os=linux ;; esac
    case $(uname -m) in arm64 | aarch64) arch=ARM64 cpu= ;; *) arch=x86_64 cpu=-march=x86-64-v2 ;; esac
    if [ $os = windows ]; then lib=basisu_windows_x86_64.lib; else lib=libbasisu_${os}_${arch}.a; fi
    [ "$lib" -nt bc7.cpp ] && [ "$lib" -nt basisu.odin ] && exit 0
    tag=$(sed -n 's/^BASIS_UNIVERSAL_TAG :: "\(.*\)"$/\1/p' basisu.odin)
    src=build/$tag
    mkdir -p build
    tmp=$(mktemp -d build/tmp.XXXXXX)
    trap 'rm -rf "$tmp"' EXIT
    if [ ! -d "$src" ]; then
        git -c advice.detachedHead=false clone -q --depth 1 --filter=blob:none --sparse -b "$tag" https://github.com/BinomialLLC/basis_universal.git "$tmp/src"
        git -C "$tmp/src" sparse-checkout set transcoder
        mv "$tmp/src" "$src"
    fi
    # The encoder shares code with the formats that stay on: UASTC, UASTC_HDR and XUASTC.
    off=
    for format in ASTC ATC BC7_MODE5 DXT1 DXT5A ETC2_EAC_A8 ETC2_EAC_RG11 FXT1 KTX2 KTX2_ZSTD PVRTC1 PVRTC2; do off="$off -DBASISD_SUPPORT_$format=0"; done
    if [ $os = windows ]; then
        vswhere="$(cygpath "$PROGRAMFILES (x86)")/Microsoft Visual Studio/Installer/vswhere.exe"
        vs=$("$vswhere" -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath | tr -d '\r')
        [ -n "$vs" ] || { echo "install the Visual Studio C++ build tools" >&2; exit 1; }
        # /MD, as VMA's library: a program can't mix the C runtimes.
        printf '%s\r\n' '@echo off' "call \"$vs\\Common7\\Tools\\vsdevcmd.bat\" -arch=x64 -host_arch=x64 -no_logo || exit /b 1" \
            "cl /nologo /c /std:c++17 /O2 /MD /EHsc /GR- /w /DNDEBUG ${off//-D//D} /I\"$(cygpath -w "$src/transcoder")\" /Fo\"$(cygpath -w "$tmp")\\\\\" \"$(cygpath -w "$src/transcoder/basisu_transcoder.cpp")\" bc7.cpp || exit /b 1" \
            "lib /nologo /out:\"$(cygpath -w "$tmp/$lib")\" \"$(cygpath -w "$tmp")\\*.obj\" || exit /b 1" >"$tmp/build.bat"
        MSYS2_ARG_CONV_EXCL='*' cmd.exe /d /c "$(cygpath -w "$tmp/build.bat")"
        mv "$tmp/$lib" "$lib"
        exit
    fi
    for file in "$src/transcoder/basisu_transcoder.cpp" bc7.cpp; do
        c++ -std=c++17 -O3 $cpu -DNDEBUG -fPIC -fno-rtti -w $off "-I$src/transcoder" -c "$file" -o "$tmp/$(basename "$file" .cpp).o"
    done
    ar rcs "$tmp/$lib" "$tmp"/*.o
    mv "$tmp/$lib" "$lib"

# Run the @(test) procs in src/app (game logic: world, entities, app).
test: prepare
    odin test src/app {{build_flags}} -out:build/veil-test

[private]
shaderc-test: prepare
    odin test src/shaderc {{build_flags}} -out:build/shaderc-test

# Exercise the CPU frame build without creating a window or GPU device.
frame-checks: prepare
    odin build tools/frame_checks {{build_flags}} -out:build/frame-checks
    ./build/frame-checks

# Check the 2D renderer off-screen on this computer's GPU; PNGs go to build/probe_draw. Linux only.
probe-draw *args: vma
    mkdir -p build
    odin build tools/probe_draw {{check_flags}} -vet-unused -vet-packages:probe_draw -out:build/probe_draw.bin
    ./build/probe_draw.bin {{args}}

# Open the Wayland probe window: -animate keeps a spinner turning, -log prints events and frames. Linux only.
probe-wayland *args: probe-wayland-build
    ./build/probe_wayland {{args}}

[private]
probe-wayland-build: vma wayland
    mkdir -p build
    odin build tools/probe_wayland {{check_flags}} -vet-unused -vet-packages:probe_wayland,platform -out:build/probe_wayland

# Generate the Wayland bindings from the system's protocol files, and the one shared/odin-wayland/protocols has,
# when those or the scanner changed. Linux only.
wayland:
    #!/usr/bin/env bash
    set -euo pipefail
    # Before 1.23 libwayland takes 4 KB a read, and key repeat needs one read to empty the socket.
    pkg-config --print-errors --exists 'wayland-client >= 1.23' 'wayland-protocols >= 1.32' 'xkbcommon' ||
        { echo "install wayland 1.23, wayland-protocols 1.32 and libxkbcommon, or newer" >&2; exit 1; }
    core=$(pkg-config --variable=pkgdatadir wayland-client)/wayland.xml
    protocols=$(pkg-config --variable=pkgdatadir wayland-protocols)
    shell=$protocols/stable/xdg-shell/xdg-shell.xml
    # Together package wp. tablet is here only because cursor-shape refers to its tool.
    wp=("$protocols"/stable/viewporter/viewporter.xml "$protocols"/staging/fractional-scale/fractional-scale-v1.xml
        "$protocols"/staging/cursor-shape/cursor-shape-v1.xml "$protocols"/unstable/tablet/tablet-unstable-v2.xml)
    out=shared/odin-wayland
    # From wlr-protocols, which few systems package.
    layer=$out/protocols/wlr-layer-shell-unstable-v1.xml
    lock=$protocols/staging/ext-session-lock/ext-session-lock-v1.xml
    generated=($out/wayland.odin $out/xdg/shell.odin $out/wlr/layer-shell.odin $out/ext/session-lock.odin)
    for xml in "${wp[@]}"; do generated+=("$out/wp/$(basename "$xml" .xml).odin"); done
    stamp=build/wayland.sources
    sources=$(cat "$core" "$shell" "${wp[@]}" $layer "$lock" $out/scanner/scanner.odin | git hash-object --stdin)
    if [ "$(cat $stamp 2>/dev/null)" = "$sources" ] && ls "${generated[@]}" >/dev/null 2>&1; then exit 0; fi
    mkdir -p build $out/xdg $out/wp $out/wlr $out/ext
    # Moved into place only when complete: builds can run side by side.
    tmp=$(mktemp -d build/wayland.XXXXXX)
    trap 'rm -rf "$tmp"' EXIT
    odin build $out/scanner -out:"$tmp/scanner"
    generate() {
        # The scanner exits with 0 even when it can't write; only its last line tells.
        [ "$("$tmp/scanner" "$1" "$tmp/new.odin" "$3" "${@:4}" | tail -n 1)" = Done ] ||
            { echo "the scanner could not generate $2 from $1" >&2; exit 1; }
        mv "$tmp/new.odin" "$2"
    }
    generate "$core" $out/wayland.odin wayland
    generate "$shell" $out/xdg/shell.odin xdg
    generate $layer $out/wlr/layer-shell.odin wlr
    generate "$lock" $out/ext/session-lock.odin ext
    # Only one file of a package may declare the libwayland procs.
    libwayland=()
    for xml in "${wp[@]}"; do
        generate "$xml" "$out/wp/$(basename "$xml" .xml).odin" wp "${libwayland[@]}"
        libwayland=(-dont-emit-libwayland)
    done
    echo "$sources" >"$tmp/stamp"
    mv "$tmp/stamp" $stamp

[private]
session-lock-build: vma wayland
    mkdir -p build
    odin build tools/session_lock {{check_flags}} -vet-unused -vet-packages:session_lock -out:build/session_lock

# List the compositor's globals, with the version each one binds at. Linux only.
wayland-globals: wayland-globals-build
    ./build/wayland_globals

[private]
wayland-globals-build: wayland
    mkdir -p build
    odin build tools/wayland_globals {{check_flags}} -vet-unused -vet-packages:main -out:build/wayland_globals
