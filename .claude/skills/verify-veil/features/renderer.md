# 3D renderer

The 3D app loads a scene and draws it with lights, shadows, particles and selection.

## Sub-features

- `frame`: what a frame draws is planned on the CPU.
- `scene`: loading, moving and picking objects.
- `culling`: the GPU leaves out what can't be seen, and matches the CPU's answer.

## How to get to it (user POV)

- `just run` on Linux or macOS. `VEIL_SCENE=<name>` picks a scene from `src/test_scenes.odin`.

## Driving it with veil.py

Preconditions: Linux or macOS, and `just`. A window opens for a moment.

- **All of it.** `python .claude/skills/verify-veil/veil.py prove renderer`.
- **Culling.** `VEIL_GPU_CULL=1 VEIL_GPU_CULL_VALIDATE=1 just run`; the log counts mismatches.
- **Speed.** `VEIL_SCENE=<name> VEIL_BENCH=600 VEIL_PRESENT_MODE=immediate just release`.

## Gotchas

- On Windows `prove renderer` fails and says that it wasn't driven. That is a gap to report, not a pass.
- `scripts/gpu_cull_validate.sh` needs helper scripts that are only on the user's Linux PC.
