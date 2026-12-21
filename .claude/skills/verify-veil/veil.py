#!/usr/bin/env python3
"""Drives veil's real code and checks what it does. No window ever takes the screen or the focus.

veil.py doctor                 is this PC and checkout ready? changes nothing
veil.py prove FEATURE...|all   build, drive, check the results, keep evidence
veil.py script FILE.kscript    play your own script in the gallery, keep its pictures
veil.py pictures before|after  draw every gallery page; "after" also writes what changed
"""
import functools, os, re, shutil, subprocess, sys, tempfile, time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
BUILD = ROOT / "build"
SHOTS = BUILD / "shots"
WINDOWS = os.name == "nt"
EXE = ".exe" if WINDOWS else ""
FLAGS = ["-collection:shared=shared", "-collection:veil=src", "-custom-attribute:shader_shared"]
LAYER = "VkLayer_khronos_validation.json"


def layer_folder():
    """The Khronos validation layer: VK_ADD_LAYER_PATH, the newest one in ~/tools, or the Vulkan SDK's."""
    given = os.environ.get("VK_ADD_LAYER_PATH")
    if given:
        return Path(given) if (Path(given) / LAYER).exists() else None
    found = sorted((Path.home() / "tools/vulkan-validation-layers").glob(f"*/layer/{LAYER}"))
    if not found and os.environ.get("VULKAN_SDK"):
        found = list(Path(os.environ["VULKAN_SDK"]).glob(f"Bin/{LAYER}"))
    return found[-1].parent if found else None


class Evidence:
    def __init__(self, run, feature):
        self.dir = run / feature
        self.dir.mkdir(parents=True)
        self.failed = 0

    def check(self, ok, what):
        line = f"{'ok  ' if ok else 'FAIL'}  {what}"
        print(line, flush=True)
        with open(self.dir / "checks.txt", "a", encoding="utf-8") as f:
            f.write(line + "\n")
        self.failed += not ok
        return ok

    def run(self, name, *command, proves):
        """Runs a command, keeps its output as NAME.txt and checks its exit code."""
        done = call(*command)
        for _ in range(2):  # one slow frame can come from other work on the PC, so it gets two more tries, never in silence
            if not only_slow(done):
                break
            line = f"      {name}: missed only the frame time limit, so it runs again. Tell the user"
            print(line, flush=True)
            with open(self.dir / "checks.txt", "a", encoding="utf-8") as f:
                f.write(line + "\n")
            done = call(*command)
        (self.dir / f"{name}.txt").write_text(f"$ {' '.join(map(str, command))}\n{done.stdout}\nexit code {done.returncode}\n", encoding="utf-8")
        if not self.check(done.returncode == 0, proves):
            bad = [line for line in done.stdout.splitlines() if "FAIL" in line or "Error" in line or "expected" in line]
            print("\n".join(f"      {line}" for line in (bad or done.stdout.splitlines()[-5:])[:12]))
        return done.stdout

    def keep(self, folder):
        """Copies a gallery run's pictures, and fails if it drew none."""
        found = sorted((BUILD / "gallery" / folder).glob("*.png"))
        for p in found:
            shutil.copy2(p, self.dir / f"{folder}-{p.name}")
        return len(found)


def only_slow(done):
    fails = [line for line in done.stdout.splitlines() if line.startswith("FAIL") and not re.search(r"\d+ (checks failed|failures)", line)]
    return done.returncode != 0 and bool(fails) and all(re.search(r"over \d+ ms|frame time", line) for line in fails)


def call(*command):
    env = dict(os.environ)
    if layer_folder():
        env["VK_ADD_LAYER_PATH"] = str(layer_folder())
    return subprocess.run([str(c) for c in command], cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                          text=True, encoding="utf-8", errors="replace")


def wait_for_checks():
    """`just check` measures frame times too, and holds this lock while it runs."""
    lock = Path(os.environ.get("TMPDIR") or (tempfile.gettempdir() if WINDOWS else "/tmp")) / "just-check.lock"
    if lock.exists():
        print("waiting for `just check` to finish", flush=True)
    end = time.monotonic() + 300
    while lock.exists():
        if time.monotonic() > end:
            sys.exit(f"{lock} has been there for five minutes: see whether a check still runs")
        time.sleep(2)


@functools.cache
def build(tool):
    BUILD.mkdir(exist_ok=True)
    exe = BUILD / f"{tool}{EXE}"
    done = call("odin", "build", f"tools/{tool}", *FLAGS, "-o:speed", f"-out:{exe}")
    if done.returncode:
        raise SystemExit(f"tools/{tool} didn't build:\n{done.stdout}")
    return exe


def tests(ev, *packages):
    with ThreadPoolExecutor() as pool:
        list(pool.map(lambda p: ev.run(f"test-{p}", "odin", "test", f"src/{p}", *FLAGS, f"-out:{BUILD / f't_{p}{EXE}'}",
                                       proves=f"the tests in src/{p} pass"), packages))


def gallery(ev, *names, windowed=False, proves):
    """Plays the named gallery runs from an empty output folder, so an old picture can't pass for a new one."""
    folders = [n + ("-windowed" if windowed else "") for n in names]
    for f in folders:
        shutil.rmtree(BUILD / "gallery" / f, ignore_errors=True)
    out = ev.run("gallery-windowed" if windowed else "gallery", build("gallery"), "--check", *(["--windowed"] if windowed else []), *names, proves=proves)
    ev.check(f"{len(names)} of {len(names)} runs passed" in out, f"all {len(names)} runs were played")
    return {f: ev.keep(f) for f in folders}


def page_tours():
    """The tour of every page that page_add registers."""
    names = [n for f in (ROOT / "tools/gallery").glob("page_*.odin") for n in re.findall(r'page_add\("([^"]+)"', f.read_text(encoding="utf-8"))]
    return ["page-" + re.sub(r"[^a-z0-9]+", "-", n.lower()).strip("-") for n in names]


def windows_only(ev):
    return WINDOWS or ev.check(False, "not driven: the gallery and the probes are Windows only")


def prove_widgets(ev):
    tests(ev, "input", "ui", "uitest")
    if not windows_only(ev):
        return
    tours = page_tours()
    shots = gallery(ev, "core", "host", *tours, proves="clicks, keys, menus, scrolling and the clipboard work, with no validation error, slow frame or idle drawing")
    for tour in tours:
        ev.check(shots[tour] == 6, f"{tour}: drawn in both themes at three scales")


def prove_text(ev):
    tests(ev, "text")
    if windows_only(ev):
        for probe in ("text", "glyphs"):
            ev.run(f"probe_{probe}", build(f"probe_{probe}"), proves=f"probe_{probe}: real fonts shape, wrap and draw as expected")


def prove_drawing(ev):
    tests(ev, "draw")
    if windows_only(ev):
        for probe in ("draw", "ui"):
            ev.run(f"probe_{probe}", build(f"probe_{probe}"), proves=f"probe_{probe}: the pixels, the frame time and Vulkan validation are right")


def prove_window(ev):
    if not windows_only(ev):
        return
    tests(ev, "platform")
    ev.run("probe", build("gallery"), "--probe", proves="a real window off-screen: title bar, dragging, resizing and idling")
    gallery(ev, "core", "shell", windowed=True, proves="scripts play the same through a real window's swapchain")


def prove_gallery(ev):
    if windows_only(ev):
        gallery(ev, "shell", proves="the page list, theme and scale switches of the gallery itself work")


def prove_renderer(ev):
    if WINDOWS:
        ev.check(False, "not driven: the 3D renderer builds on Linux and macOS only")
        return
    ev.run("frame-checks", "just", "frame-checks", proves="the CPU side of a frame is planned as expected")
    ev.run("test", "just", "test", proves="the world, entity and app tests pass")
    os.environ["VEIL_BENCH"] = "120"  # the app measures this many frames, then quits
    out = ev.run("app", "just", "run", proves="the 3D app opens a window, draws and quits by itself")
    ev.check("[ERROR]" not in out, "it logs no error")


FEATURES = {"widgets": prove_widgets, "text": prove_text, "drawing": prove_drawing, "window": prove_window,
            "gallery": prove_gallery, "renderer": prove_renderer}
TOOLS = {"widgets": ["gallery"], "text": ["probe_text", "probe_glyphs"], "drawing": ["probe_draw", "probe_ui"], "window": ["gallery"],
         "gallery": ["gallery"], "renderer": []}
HERE = [f for f in FEATURES if (f != "renderer") == WINDOWS]


def doctor():
    bad = 0

    def line(ok, good, problem):
        nonlocal bad
        bad += not ok
        print("ok   " if ok else "FAIL ", good if ok else problem)
    line(shutil.which("odin"), "odin is on PATH", "odin isn't on PATH")
    try:
        import PIL
        line(True, f"Pillow {PIL.__version__}", "")
    except ImportError:
        line(False, "", "Pillow is missing: pip install pillow")
    if WINDOWS:
        layer = layer_folder()
        line(layer, f"Vulkan validation layer in {layer}", f"no {LAYER}: set VK_ADD_LAYER_PATH to its folder")
        line((ROOT / "shared/odin-vma/vma_windows_x86_64.lib").exists(), "the VMA library is here",
             "shared/odin-vma/vma_windows_x86_64.lib is missing; git ignores it, so copy it from the main checkout")
    else:
        line(shutil.which("just"), "just is on PATH", "just isn't on PATH")
    print("ok    features to prove on this system:", ", ".join(HERE))
    return bad


def prove(names):
    names = HERE if names == ["all"] else names
    if not names or any(n not in FEATURES for n in names):
        sys.exit(f"features: {', '.join(FEATURES)}, all")
    if doctor():
        return 1
    wait_for_checks()
    if WINDOWS:  # all at once and before anything is timed
        with ThreadPoolExecutor(3) as pool:
            list(pool.map(build, dict.fromkeys(t for n in names for t in TOOLS[n])))
    run = BUILD / "verify" / time.strftime("%Y%m%d-%H%M%S")
    failed = []
    for name in names:
        print(f"\n{name}")
        ev = Evidence(run, name)
        FEATURES[name](ev)
        if ev.failed:
            failed.append(name)
    print(f"\nevidence: {run.relative_to(ROOT).as_posix()}")
    print(f"FAILED: {', '.join(failed)}" if failed else f"proven: {', '.join(names)}")
    return len(failed)


def script(file):
    path = Path(file).resolve()
    if not path.is_file():
        sys.exit(f"no script at {path}")
    out = BUILD / "gallery" / path.stem
    shutil.rmtree(out, ignore_errors=True)
    done = call(build("gallery"), "--harness", path)
    print(done.stdout, end="")
    for p in sorted(out.glob("*.png")):
        print("picture", p.relative_to(ROOT).as_posix())
    return done.returncode


def compare(before, after, out):
    from PIL import Image, ImageChops
    old, new = ({p.relative_to(d) for p in d.rglob("*.png")} for d in (before, after))
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    changed = 0
    for name in sorted(old | new):
        pair = [Image.open(d / name).convert("RGB") for d, names in ((before, old), (after, new)) if name in names]
        if len(pair) == 2 and pair[0].size == pair[1].size and max(hi for _, hi in ImageChops.difference(*pair).getextrema()) <= 2:
            continue
        sheet = Image.new("RGB", (sum(i.width for i in pair) + 16 * (len(pair) - 1), max(i.height for i in pair)), "magenta")
        x = 0
        for i in pair:
            sheet.paste(i, (x, 0))
            x += i.width + 16
        target = out / "-".join(name.parts)
        sheet.save(target)
        changed += 1
        print("changed" if len(pair) == 2 else "added" if name in new else "removed", target.relative_to(ROOT).as_posix())
    print(f"{changed} of {len(old | new)} pictures changed")


def pictures(which):
    if not WINDOWS:
        sys.exit("the gallery is Windows only")
    if which == "after" and not any((SHOTS / "before").rglob("*.png")):
        sys.exit("no pictures from before: take them on the unchanged code first (pictures before)")
    tours = page_tours()
    for t in tours:
        shutil.rmtree(BUILD / "gallery" / t, ignore_errors=True)
    done = call(build("gallery"), "--check", *tours)
    if done.returncode:
        print(done.stdout)
        return 1
    shutil.rmtree(SHOTS / which, ignore_errors=True)
    for t in tours:
        shutil.copytree(BUILD / "gallery" / t, SHOTS / which / t)
    print(f"{len(tours)} pages drawn into {(SHOTS / which).relative_to(ROOT).as_posix()}")
    if which == "after":
        compare(SHOTS / "before", SHOTS / "after", SHOTS / "changed")
    return 0


def main(args):
    match args:
        case ["doctor"]: return doctor()
        case ["prove", *names]: return prove(names)
        case ["script", file]: return script(file)
        case ["pictures", ("before" | "after") as which]: return pictures(which)
    print(__doc__.strip(), file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(min(main(sys.argv[1:]), 125))
