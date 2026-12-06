#!/usr/bin/env python3
"""Render the acrylic material on a private Hyprland display and measure live pixel displacement."""

import argparse
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

REPO = Path(__file__).resolve().parents[1]
SHADER = Path("hypr/shaders/acrylicfinish.frag")
WIDTH, HEIGHT = 960, 600
LEFT, TOP, LENS_W, LENS_H = 180, 105, 600, 360


def chart(path):
    # Print-like detail, broad colour boundaries, and two green registration marks.
    y, x = np.mgrid[:HEIGHT, :WIDTH + 100]
    bands = np.sin(x / 103 + 1.6 * np.cos(y / 111))
    glow = np.exp(-((x - 720) / 267) ** 2 - ((y - 142) / 193) ** 2)
    pixels = np.stack((93 + 49 * bands + 88 * glow, 67 + 18 * bands + 71 * glow,
                       136 - 48 * bands + 30 * glow), axis=-1).astype(np.uint8)
    img = Image.fromarray(pixels)
    d = ImageDraw.Draw(img)
    font = "/usr/share/fonts/TTF/DejaVuSans.ttf"
    if not Path(font).exists():
        font = subprocess.check_output(["fc-match", "-f", "%{file}", "sans-serif"], text=True)
    small = ImageFont.truetype(font, 16)
    large = ImageFont.truetype(font, 42)
    for xx in range(0, img.width, 24):
        d.line((xx, 0, xx, HEIGHT), fill="#967b99")
    for yy in range(0, HEIGHT, 24):
        d.line((0, yy, img.width, yy), fill="#91748b")
    for i in range(8):
        d.arc((381 - i * 16, 28 - i * 16, 790 + i * 16, 437 + i * 16),
              155, 405, fill="#ffd29a", width=3)
    d.text((50, 73), "Refraction study", font=large, fill="white")
    for row in range(7):
        d.text((60, 149 + row * 38), "TYPE   0123456789   /   Fine lines through glass",
               font=small, fill="#f7eddf")
    mid = TOP + LENS_H // 2
    d.rectangle((LEFT + 56, mid - 39, LEFT + 59, mid + 39), fill="#32ff54")
    d.rectangle((LEFT + 130, TOP + 12, LEFT + 133, TOP + LENS_H - 12), fill="#32ff54")
    img.save(path)

    # A dark split terminal with tightly spaced text, like an occupied desktop.
    terminal = Image.new("RGB", img.size, "#191620")
    draw = ImageDraw.Draw(terminal)
    mono_path = subprocess.check_output(["fc-match", "-f", "%{file}", "monospace"], text=True)
    mono = ImageFont.truetype(mono_path, 13)
    text = ("  display     geometry      scale     refresh", "  HDMI-1      1920x1080     1.00      60 Hz",
            "  DP-1        2560x1440     1.25     120 Hz", "  |----|----|----|----|----|----|----|")
    for left in (0, img.width // 2):
        draw.rectangle((left, 0, left + img.width // 2 - 6, HEIGHT), fill="#24212d" if left else "#181b24")
        for line, y in enumerate(range(5, HEIGHT - 12, 17)):
            draw.text((left + 7, y), text[line % 4], font=mono, fill=("#eee3e4", "#a3c4f2", "#e7b4a8", "#95c6b6")[line % 4])
        draw.rectangle((left, 203, left + img.width // 2 - 6, 210), fill="#736477")
    terminal.save(path.with_name("terminal.png"))


FIXTURE = """import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.modules.common.widgets as Widgets
ShellRoot {
    id: root
    property bool hasLens: false
    property int scroll: 0
    property bool showBar: false
    property bool terminalScene: false
    Window {
        visible: true; title: "Backdrop chart"; flags: Qt.Window | Qt.FramelessWindowHint
        width: 960; height: 600; color: "#262533"
        Image {
            x: -root.scroll; width: parent.width + 100; height: parent.height
            source: root.terminalScene ? "terminal.png" : "chart.png"; fillMode: Image.Tile; smooth: false
        }
    }
    Window {
        visible: root.hasLens; title: "Glass specimen"; flags: Qt.Window | Qt.FramelessWindowHint
        width: 600; height: 360; color: "#101c1828"
        Rectangle {
            x: 220; y: 267; width: 160; height: 45; radius: 22; color: "#252132"
            Text { anchors.centerIn: parent; color: "#f6efff"; text: "Foreground"; font.pixelSize: 18 }
        }
    }
    PanelWindow {
        visible: root.showBar
        WlrLayershell.namespace: "quickshell:bar"
        anchors { bottom: true; left: true; right: true }
        margins.bottom: 18
        implicitHeight: 36
        exclusionMode: ExclusionMode.Ignore
        color: "transparent"
        BackgroundEffect.blurRegion: Region { item: strip; radius: 18 }
        Widgets.GlassSurface {
            id: strip
            anchors.fill: parent
            radius: 18
            surfaceOpacity: 0.04
            baseColor: "#202030"
        }
    }
    IpcHandler {
        target: "specimen"
        function lens(value: bool): void { root.hasLens = value }
        function scrollTo(value: int): void { root.scroll = value }
        function terminal(value: bool): void { root.terminalScene = value }
        function bar(value: bool): void { root.showBar = value }
        function barState(): string { return JSON.stringify([strip.materialOpacity, strip.shaderReady]) }
    }
}
"""


def wait_for(check, timeout=12):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        try:
            value = check()
            if value:
                return value
        except (subprocess.SubprocessError, json.JSONDecodeError):
            pass
        time.sleep(0.06)
    raise RuntimeError(f"Timed out waiting for {check}")


def measure(images):
    def marker(img, x, before=39, after=12):
        # Peak chroma robustly tracks the centre even with Kawase scatter behind it.
        row = img[TOP + LENS_H // 2 - 6:TOP + LENS_H // 2 + 6].astype(float).mean(axis=0)
        strip = row[x - before:x + after]
        chroma = strip[:, 1] - np.maximum(strip[:, 0], strip[:, 2])
        return round(x - before + np.where(chroma >= chroma.max() - 8)[0].mean(), 2), float(chroma.max())

    locations = {}
    for key in ("reference", "stock", "matched", "zero", "strong", "soft", "preset", "sixty"):
        locations[key] = [marker(images[key], x) for x in (LEFT + 56, LEFT + 130)]
    print(json.dumps(locations, indent=2), flush=True)
    for col, minimum in enumerate((16, 3)):
        ref = locations["reference"][col][0]
        assert abs(locations["zero"][col][0] - ref) <= 1.5, locations
        assert ref - locations["strong"][col][0] >= minimum, locations
        assert locations["strong"][col][1] > locations["soft"][col][1] + 65, locations
        assert abs(locations["preset"][col][0] - locations["strong"][col][0]) <= 2, locations
        assert locations["stock"][col][0] - locations["matched"][col][0] >= 3, locations
    # Measure curvature away from the shoulder. Translation, tilt and uniform
    # magnification all keep the mark straight and fail this test.
    ys = np.arange(TOP + 72, TOP + LENS_H - 72, 3)
    def line_bow(img):
        strip = img[ys, LEFT + 90:LEFT + 172].astype(float)
        chroma = strip[:, :, 1] - np.maximum(strip[:, :, 0], strip[:, :, 2])
        xs = chroma.argmax(axis=1)
        assert chroma.max(axis=1).min() > 10
        residual = xs - np.polyval(np.polyfit(ys, xs, 1), ys)
        return float(np.percentile(residual, 96) - np.percentile(residual, 4))
    straight = line_bow(images["zero"])
    bowed = line_bow(images["preset"])
    assert straight < 1 and bowed > 6, (straight, bowed)
    def fine_contrast(img):
        field = img[TOP+40:TOP+225, LEFT+16:LEFT+LENS_W-16].astype(float).mean(axis=2)
        return sum(np.abs(np.diff(field, n=2, axis=axis)).mean() for axis in (0, 1))
    contrast_ratio = fine_contrast(images["preset"]) / fine_contrast(images["strong"])
    assert 0.10 < contrast_ratio < 0.55, contrast_ratio
    def broad_contrast(img):
        filtered = np.asarray(Image.fromarray(img).filter(ImageFilter.GaussianBlur(12)))
        body = filtered[TOP+50:TOP+225, LEFT+25:LEFT+LENS_W-45]
        return float(body.std(axis=(0, 1)).mean())
    broad_ratio = broad_contrast(images["preset"]) / broad_contrast(images["strong"])
    assert 0.85 < broad_ratio < 1.15, broad_ratio
    locations["preset_optics"] = dict(interior_bow_px=round(bowed, 2),
                                      fine_contrast_fraction=round(float(contrast_ratio), 3),
                                      broad_contrast_fraction=round(broad_ratio, 3))
    plain = images["preset"].astype(float)
    moved = images["scrolled"].astype(float)
    inner = (slice(TOP + 45, TOP + 245), slice(LEFT + 25, LEFT + LENS_W - 25))
    # The app scrolls 22 px behind a fixed lens. Track its mark through the
    # diffusion instead of rewarding crisp high-frequency changes.
    initial = locations["preset"][1][0]
    scrolled, chroma = marker(images["scrolled"], round(initial - 22), before=15, after=16)
    assert 12 < initial - scrolled < 34 and chroma > 10, (initial, scrolled, chroma)
    assert np.abs(moved[inner] - plain[inner]).mean() > 3
    # The opaque client label lies above both backdrop inputs.
    label = (slice(TOP + 276, TOP + 301), slice(LEFT + 243, LEFT + 360))
    assert np.abs(moved[label] - plain[label]).max() <= 1
    return locations


def prepare_shell(env):
    config = Path(env["XDG_CONFIG_HOME"])
    shell = config / "quickshell/ii"
    shutil.copytree(REPO / "dots/.config/quickshell/ii", shell)
    # The shared-temp cleanup in Directories is outside the disposable profile.
    directories = shell / "modules/common/Directories.qml"
    directories.write_text(directories.read_text().split("    // Cleanup on init")[0] + "}\n")
    prefs = config / "illogical-impulse/config.json"
    prefs.parent.mkdir(parents=True)
    prefs.write_text(json.dumps({"appearance": {"transparency": {"enable": True}, "liquidGlass": {
        "enable": True, "style": "balanced", "tintOpacity": 0.04}}}))
    helper = Path.home() / ".local/bin/desktop-effects"
    helper.parent.mkdir(parents=True)
    helper.symlink_to(REPO / "dots/.local/bin/desktop-effects")
    animation_dir = config / "hypr/custom/animations"
    shutil.copytree(REPO / "dots/.config/hypr/custom/animations", animation_dir)
    return shell


def exercise_settings(shell, start, command, fixture, frame, images):
    helper = Path.home() / ".local/bin/desktop-effects"
    entry = shell / "settings.qml"
    init = entry.read_text().rstrip()
    assert init.endswith("}")
    entry.write_text(init[:-1] + """
    IpcHandler {
        target: "glassTest"
        function reveal(): void { root.navigate("effects") }
        function report(): string {
            const fx = designPage.effectsEditor;
            return JSON.stringify([root.glassBackdrop, root.color.a, root.readingSurfaceOpacity,
                                   fx.ready && !fx.busy, fx.draft.acrylic_refraction, fx.draft.acrylic_clarity]);
        }
        function tune(): void {
            const rows = [designPage.effectsEditor];
            while (rows.length) {
                const item = rows.pop();
                if (item.objectName === "designLensRefraction") item.valueEdited(38);
                if (item.objectName === "designCoreClarity") item.valueEdited(72);
                for (const child of item.children || []) rows.push(child);
            }
            designPage.applyEffects();
        }
    }
}
""")
    fixture("bar", "false")
    fixture("terminal", "true")
    prefs = shell.parents[1] / "illogical-impulse/config.json"
    settings = json.loads(prefs.read_text())
    settings["appearance"]["liquidGlass"]["style"] = "frosted"
    prefs.write_text(json.dumps(settings))
    start(["/usr/bin/qs", "-p", str(entry)], "settings")

    def ipc(method):
        return command("/usr/bin/qs", "-p", str(entry), "ipc", "call", "glassTest", method)

    wait_for(lambda: json.loads(ipc("report"))[3])
    ipc("reveal")
    state = json.loads(ipc("report"))
    assert state[0] and 0.03 <= state[1] < 0.35 and 0.5 <= state[2] < 0.8, state
    frame("settings")
    fixture("scrollTo", "22")
    frame("settings-scrolled")
    # Header, reading card, and rail are all within the real settings window.
    change = np.abs(images["settings"].astype(float) - images["settings-scrolled"].astype(float))
    assert change[85:330, 90:810].mean() > 1
    ipc("tune")
    wait_for(lambda: json.loads(ipc("report"))[3:] == [True, 38, 72])
    for key, value in (("refraction", 38), ("clarity", 0.72)):
        field = json.loads(command("hyprctl", "-j", "getoption", "decoration:blur:acrylic:" + key))
        assert abs(field["float"] - value) < 0.001, field
    command(str(helper), "preset", "light")
    wait_for(lambda: json.loads(ipc("report"))[:3] == [False, 1, 1])


def render(work, output, motion_preview):
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    env = os.environ.copy()
    config = work / "hyprland.lua"
    config.write_text('''
hl.monitor({output="",mode="960x600@60",position="auto",scale=1})
hl.monitor({output="GLASS-SECOND",mode="1920x1080@60",position="1920x500",scale=1})
hl.config({animations={enabled=false},debug={disable_logs=false},
           general={border_size=0,gaps_in=0,gaps_out=0},
           decoration={rounding=24,shadow={enabled=false},blur={enabled=true,variant="acrylic",
             xray=false,size=7,passes=3,noise=0.012,contrast=0.98,brightness=0.97,vibrancy=0.55,
             acrylic={bulb=36,refraction=42,clarity=0.6,aberration=0.12,tint="rgba(eef5ff0f)"}}},
           xwayland={enabled=false},misc={disable_hyprland_logo=true,disable_splash_rendering=true,disable_watchdog_warning=true},
           input={follow_mouse=0}})
hl.window_rule({match={title="^Backdrop chart$"},float=true, no_blur=true,rounding=0,move={0,0}, size={960,600}})
hl.window_rule({match={title="^Glass specimen$"},float=true,move={180,105},size={600,360}})
hl.window_rule({match={title="^illogical-impulse Settings$"},float=true,move={48,26},size={864,548}})
''')
    processes = []

    def start(args, name):
        with (output / (name + ".log")).open("w") as log:
            processes.append(subprocess.Popen(args, env=env, stdout=log, stderr=subprocess.STDOUT,
                                              start_new_session=True))

    def command(*args):
        return subprocess.check_output(args, env=env, stderr=subprocess.DEVNULL, timeout=6, text=True).strip()

    def ctl(*args):
        return command("hyprctl", *args)

    def clients():
        return {c["title"]: c for c in json.loads(ctl("-j", "clients"))}

    shell = prepare_shell(env)
    entry = shell / "fixture.qml"
    entry.write_text(FIXTURE)
    chart(shell / "chart.png")
    images = {}

    def frame(name, screen=None):
        time.sleep(0.18)
        path = output / (name + ".png")
        command("grim", "-o", screen or monitor, str(path))
        images[name] = np.array(Image.open(path).convert("RGB"))

    def fixture(method, *args):
        return command("/usr/bin/qs", "-p", str(entry), "ipc", "call", "specimen", method, *args)

    def optics(refraction, clarity):
        assert ctl("eval", "hl.config({decoration={blur={acrylic={refraction=%d,clarity=%f}}}})"
                   % (refraction, clarity)) == "ok"

    try:
        start(["kwin_wayland", "--virtual", "--width", str(WIDTH), "--height", str(HEIGHT),
               "--no-lockscreen", "--no-global-shortcuts", "--no-kactivities", "--socket", "parent"], "kwin")
        wait_for(lambda: (runtime / "parent").is_socket())
        env.update(WAYLAND_DISPLAY="parent", QT_QPA_PLATFORM="wayland")
        start(["Hyprland", "--config", str(config)], "hyprland")
        ipc_socket = wait_for(lambda: next((runtime / "hypr").glob("*/.socket.sock"), None))
        env["HYPRLAND_INSTANCE_SIGNATURE"] = ipc_socket.parent.name
        env["WAYLAND_DISPLAY"] = wait_for(lambda: next((p.name for p in runtime.glob("wayland-*") if p.is_socket()), None))
        monitor = wait_for(lambda: json.loads(ctl("-j", "monitors")))[0]["name"]
        assert not ctl("configerrors"), ctl("configerrors")
        start(["/usr/bin/qs", "-p", str(entry)], "fixture")
        wait_for(lambda: "Backdrop chart" in clients())
        frame("reference")
        fixture("lens", "true")
        spec = wait_for(lambda: clients().get("Glass specimen"))
        assert (spec["at"], spec["size"]) == ([LEFT, TOP], [LENS_W, LENS_H]), spec
        frame("stock")
        installed = Path(env["XDG_CONFIG_HOME"]) / SHADER
        installed.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(REPO / "dots/.config" / SHADER, installed)
        assert ctl("reloadshaders") == "ok"
        # Damage the underlying client so the new finish must render at the same settings.
        fixture("scrollTo", "1")
        fixture("scrollTo", "0")
        frame("matched")

        # Exercise the real preset entry point and its generated Lua.
        helper = REPO / "dots/.local/bin/desktop-effects"
        module = Path(env["XDG_CONFIG_HOME"]) / "hypr/custom/cinematic-effects.lua"
        with config.open("a") as lua:
            lua.write('dofile(' + json.dumps(str(module)) + ')\n')
            lua.write('hl.config({general={border_size=0},decoration={shadow={enabled=false},glow={enabled=false}},animations={enabled=false}})\n')
        preset = json.loads(command(str(helper), "preset", "liquid_glass"))
        assert not ctl("configerrors"), ctl("configerrors")
        for key, value in (("refraction", preset["acrylic_refraction"]), ("clarity", preset["acrylic_clarity"]/100)):
            assert abs(json.loads(ctl("-j", "getoption", "decoration:blur:acrylic:"+key))["float"] - value) < 0.001
        frame("preset")
        for name, bend, clarity in (("zero", 0, 1), ("strong", 42, 1), ("soft", 42, 0), ("sixty", 42, 0.6)):
            optics(bend, clarity)
            frame(name)
        optics(preset["acrylic_refraction"], preset["acrylic_clarity"]/100)
        fixture("scrollTo", "22")
        frame("scrolled")
        fixture("scrollTo", "0")
        before_move = clients()["Glass specimen"]
        assert ctl("dispatch", f'hl.dsp.window.move({{window="address:{before_move["address"]}",x=112,y=70,relative=false}})') == "ok"
        wait_for(lambda: clients()["Glass specimen"]["at"] == [112, 70])
        frame("translated")
        old = images["preset"].astype(float)
        new = images["translated"].astype(float)
        assert np.abs(old[175:330, 220:580] - new[175:330, 220:580]).mean() > 5
        if motion_preview:
            frames = []
            path = work / "moving.png"
            for tick in range(25):
                x = 76 + 9 * tick
                y = 82 + 2 * tick
                ctl("dispatch", f'hl.dsp.window.move({{window="address:{before_move["address"]}",x={x},y={y},relative=false}})')
                time.sleep(0.07)
                command("grim", "-o", monitor, str(path))
                with Image.open(path) as shot:
                    frames.append(shot.convert("RGB"))
            frames[0].save(output / "motion.webp", save_all=True, append_images=frames[1:] + frames[-2:0:-1],
                           duration=65, loop=0, quality=88, method=3)
        fixture("lens", "false")
        fixture("bar", "true")
        wait_for(lambda: json.loads(fixture("barState")) == [0.04, True])
        for name, bend in (("bar-straight", 0), ("bar-bent", 42)):
            optics(bend, 1)
            frame(name)
        delta = np.abs(images["bar-bent"].astype(float) - images["bar-straight"].astype(float))
        assert delta[HEIGHT-52:HEIGHT-19, 30:WIDTH-30].mean() > 2
        assert delta[40:HEIGHT-75, 30:WIDTH-30].max() <= 1
        optics(preset["acrylic_refraction"], preset["acrylic_clarity"]/100)
        exercise_settings(shell, start, command, fixture, frame, images)
        # Repeat on an offset output with the large Settings window clipped by its
        # right edge. Sampling geometry must be relative to the correct output.
        command(str(helper), "preset", "liquid_glass")
        second = "GLASS-SECOND"
        assert ctl("output", "create", "headless", second) == "ok"
        wait_for(lambda: any(m["name"] == second and m["x"] == 1920 and m["y"] == 500
                             for m in json.loads(ctl("-j", "monitors"))))
        workspace = clients()["illogical-impulse Settings"]["workspace"]["id"]
        assert ctl("dispatch", f'hl.dsp.workspace.move({{workspace="{workspace}",monitor="{second}"}})') == "ok"
        assert ctl("dispatch", f'hl.dsp.focus({{monitor="{second}"}})') == "ok"
        assert ctl("dispatch", f'hl.dsp.focus({{workspace="{workspace}"}})') == "ok"
        target = wait_for(lambda: next((m for m in json.loads(ctl("-j", "monitors"))
                                        if m["name"] == second and m["activeWorkspace"]["id"] == workspace), None))
        for title, (x, y, w, h) in (("Backdrop chart", (1920, 500, 1920, 1080)),
                                    ("illogical-impulse Settings", (2682, 567, 1180, 800))):
            addr = clients()[title]["address"]
            assert ctl("eval", f'local w=hl.get_window("address:{addr}"); '
                       f'hl.dispatch(hl.dsp.window.resize({{window=w,x={w},y={h},relative=false}})); '
                       f'hl.dispatch(hl.dsp.window.move({{window=w,x={x},y={y},relative=false}}))') == "ok"
            wait_for(lambda: (clients()[title]["size"], clients()[title]["at"]) == ([w,h],[x,y]))
            assert clients()[title]["monitor"] == target["id"]
        optics(0, preset["acrylic_clarity"]/100)
        frame("settings-fullsize-straight", second)
        optics(preset["acrylic_refraction"], preset["acrylic_clarity"]/100)
        frame("settings-fullsize", second)
        sample = (slice(200, 660), slice(1070, 1840))
        fullsize_delta = np.abs(images["settings-fullsize"][sample].astype(float)
                                - images["settings-fullsize-straight"][sample].astype(float)).mean()
        assert fullsize_delta > 1.5, fullsize_delta
        shutil.copy2(ipc_socket.parent / "hyprland.log", output / "renderer.log")
        locations = measure(images)
        locations["preset_optics"]["fullsize_settings_refraction_delta"] = round(float(fullsize_delta), 2)
        (output / "measurements.json").write_text(json.dumps(locations, indent=2) + "\n")
    finally:
        for proc in reversed(processes):
            if proc.poll() is None:
                os.killpg(proc.pid, signal.SIGTERM)
                try:
                    proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    os.killpg(proc.pid, signal.SIGKILL)
                    proc.wait()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path)
    parser.add_argument("--motion-preview", action="store_true")
    parser.add_argument("--private-work", type=Path, help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.private_work:
        render(args.private_work, args.output, args.motion_preview)
        return
    with tempfile.TemporaryDirectory(prefix="glass-") as temp:
        work = Path(temp)
        dest = args.output.resolve() if args.output else work / "images"
        dest.mkdir(parents=True, exist_ok=True)
        env = {"PATH": "/usr/bin", "LANG": "C.UTF-8", "HOME": str(work / "home"),
               "XDG_CONFIG_HOME": str(work / "home/.config"), "XDG_RUNTIME_DIR": str(work / "run"),
               "XDG_CACHE_HOME": str(work / "cache"), "XDG_DATA_HOME": str(work / "data"),
               "XDG_STATE_HOME": str(work / "state"), "QT_QPA_PLATFORM": "offscreen",
               "QT_NO_XDG_DESKTOP_PORTAL": "1", "QT_QPA_PLATFORMTHEME": "", "NO_AT_BRIDGE": "1",
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent-glass-test-bus",
               "AQ_DRM_DEVICES": "/nonexistent-glass-test-device", "BROWSER": "/usr/bin/false",
               "PIPEWIRE_REMOTE": "absent-glass-test-socket", "OPENBLAS_NUM_THREADS": "1",
               "LIBGL_ALWAYS_SOFTWARE": "1", "LP_NUM_THREADS": "2"}
        for key in ("HOME", "XDG_CONFIG_HOME", "XDG_RUNTIME_DIR", "XDG_CACHE_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME"):
            Path(env[key]).mkdir(mode=0o700, parents=True, exist_ok=True)
        args_inner = [sys.executable, str(Path(__file__).resolve()), "--private-work", temp, "--output", str(dest)]
        if args.motion_preview:
            args_inner.append("--motion-preview")
        subprocess.run(["dbus-run-session", "--", *args_inner], env=env, check=True, timeout=100)


if __name__ == "__main__":
    main()
