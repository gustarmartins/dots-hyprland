"""Dock regressions using the bar suite's private two-output Hyprland session."""
import json
import os
from pathlib import Path
import struct
import time
from urllib.parse import quote


def exercise(first, second, ipc, run, launch, until, layers, monitors, connect_pointer, settings, out):
    def config(path, value):
        reply = json.loads(ipc("test", "set", path, quote(json.dumps(value))))
        assert reply["value"] == value, (path, reply)

    def states():
        return {row["output"]: row for row in json.loads(ipc("dock", "status"))}

    def geometry(output):
        return json.loads(ipc("test", "geometry", output))

    def choose(output, field, value):
        reply = ipc("test", "choose", output, field, "@" + value)
        assert reply == "ok", (output, field, value, reply)

    def layer(output):
        return next((s for s in layers()[output] if s["namespace"] == "quickshell:dock"), None)

    def active():
        return json.loads(run("hyprctl", "-j", "activewindow"))

    def fullscreen(mode):
        run("hyprctl", "dispatch", 'hl.dsp.window.fullscreen({mode="fullscreen",action="' + mode + '"})')

    config("dock.enable", True)
    config("dock.pinnedApps", ["org.kde.dolphin"])
    config("bar.perMonitor", True)
    config("bar.monitorOverrides", [dict(output=first, edge="bottom", visibility="hover"), dict(output=second, edge="left")])
    until("opposite each bar", lambda: {k: v["edge"] for k, v in states().items()} == {first: "top", second: "right"})
    run("hyprctl", "dispatch", f'hl.dsp.focus({{monitor="{first}"}})')
    launch(["foot", "--app-id=foot", "/usr/bin/sleep", "180"], "dock-client")
    until("private app", lambda: active().get("class") == "foot")
    ipc("test", "showSettings", "true")
    until("picker without a window fetch", lambda: json.loads(ipc("test", "state")).get("source") == "")
    assert ipc("test", "press", "dock-fetch-open") == "true"
    until("manual open-app snapshot", lambda: "foot" in (json.loads(ipc("test", "state")).get("ids") or []))
    assert ipc("test", "press", "dock-pin-foot") == "true"
    until("pin written", lambda: json.loads(settings.read_text())["dock"]["pinnedApps"] == ["org.kde.dolphin", "foot"])
    assert ipc("test", "press", "dock-most-used") == "false"
    # Opening this page and toggling the integration never fetches open apps.
    initial_ids = json.loads(ipc("test", "state"))["ids"]
    config("dock.usageSuggestions", True)
    assert not (out/"home/collector.pid").exists()
    config("cryod.enabled", True)
    pidfile = out/"home/collector.pid"
    until("usage collector starts on opt-in", pidfile.exists)
    pid = int(pidfile.read_text())
    until("collector consumes the existing receipt", lambda: (out/"home/collector.samples").exists())
    if os.environ.get("QS_TEST_DOCK_USAGE"):
        feed = out/"fixture-cryod/focus.json"
        sample_log = out/"home/collector.samples"
        for seq in (1, 2):
            before = sample_log.stat().st_size
            mono = time.monotonic_ns() // 1000000
            boot = time.clock_gettime_ns(time.CLOCK_BOOTTIME) // 1000000
            report = dict(version=1, uid=os.getuid(), daemon_generation=3, epoch=4, sequence=seq,
                          fresh=True, enabled=True, mode_known=True, session_known=True, session_active=True,
                          session_idle=False, session_locked=False, received_ms=mono, valid_until_ms=mono+15000,
                          received_boottime_ms=boot, valid_until_boottime_ms=boot+15000,
                          published_unix_ms=time.time_ns()//1000000,
                          windows=[dict(uid=os.getuid(), focused=True, visible=True, app_id="footclient")])
            temp = feed.with_suffix(".new")
            temp.write_text(json.dumps(report))
            temp.replace(feed)
            until("native receipt consumed", lambda: sample_log.stat().st_size > before)
        config("dock.usageSuggestions", False)
        until("real collector flushes on stop", lambda: not Path(f"/proc/{pid}").exists())
        config("dock.usageSuggestions", True)
        until("real collector restarts", lambda: int(pidfile.read_text()) != pid)
        pid = int(pidfile.read_text())
    assert json.loads(ipc("test", "state"))["ids"] == initial_ids
    assert ipc("test", "press", "dock-most-used") == "true"
    until("ranked suggestions", lambda: json.loads(ipc("test", "state"))["ids"] == ["footclient"])
    assert ipc("test", "press", "dock-pin-footclient") == "true"
    until("usage pin saved", lambda: "footclient" in json.loads(settings.read_text())["dock"]["pinnedApps"])
    config("dock.usageSuggestions", False)
    until("collector exits on opt-out", lambda: not Path(f"/proc/{pid}").exists())
    assert json.loads(ipc("test", "state"))["ids"] == []
    assert ipc("test", "press", "dock-most-used") == "false"
    config("cryod.enabled", False)
    fx = out/"home/.local/state/desktop-effects/state.json"
    for preset, profile, expected in [("balanced", "", 170), ("cinematic", "", 340),
                                      ("liquid_glass", "", 320), ("light", "disable.lua", 0)]:
        fx.write_text(json.dumps(dict(preset=preset, animation_profile=profile, tempo=100, blur=True)))
        until("shared workspace motion " + preset, lambda: json.loads(ipc("test", "motion"))["duration"] == expected)
    config("dock.monitorOverrides", [dict(output=second, pinnedApps=["footclient"], windows="display")])
    until("output-only pins", lambda: geometry(second)["ids"] == ["footclient"])
    # Click the button from an output other than keyboard focus.
    ipc("test", "openOverview", second)
    until("overview opens on the dock output", lambda: any(l["namespace"] == "quickshell:overview" for l in layers()[second]))
    ipc("test", "closeOverview")
    choose(first, "edge", "bottom")
    choose(first, "alignment", "start")
    choose(second, "edge", "left")
    choose(second, "visibility", "pinned")
    choose(second, "windows", "display")
    ipc("test", "showSettings", "false")
    until("shared bar edges", lambda: states()[first]["edge"] == "bottom" and states()[second]["sharedZone"] > 0)
    until("only one desktop reservation", lambda: next(m for m in monitors() if m["name"] == second)["reserved"][0] == states()[second]["sharedZone"])
    # The pinned second display keeps its desktop zone when the first dock is transient.
    assert not states()[first]["pinned"]
    pointer = connect_pointer(first, "-dock")
    def move(x, y):
        pointer.sendall(struct.pack("!BBHH", 5, 0, round(x), round(y)))
    try:
        move(700, 350)
        until("occupied desktop hides the dock", lambda: not states()[first]["revealed"])
        for edge, index in [("bottom", 3), ("top", 1), ("left", 0), ("right", 2)]:
            config("bar.monitorOverrides", [dict(output=first, edge=edge, visibility="hover"), dict(output=second, edge="left")])
            choose(first, "edge", edge)
            until("resolved same edge " + edge, lambda: states()[first]["barEdge"] == edge and states()[first]["edge"] == edge)
            monitor = next(m for m in monitors() if m["name"] == first)
            def aligned():
                surface = layer(first)
                geo = geometry(first)
                if not surface or not geo:
                    return False
                dx, dy = surface["x"] - monitor["x"], surface["y"] - monitor["y"]
                offsets = [dx, dy, monitor["width"] - dx - surface["w"], monitor["height"] - dy - surface["h"]]
                return offsets[index] == geo["bar"]
            until("layer inside the " + edge + " bar", aligned)
            surface = layer(first)
            geo = geometry(first)
            x, y, w, h = geo["mask"]
            move(surface["x"] - monitor["x"] + x + w / 2, surface["y"] - monitor["y"] + y + h / 2)
            until("hover reveal " + edge, lambda: geometry(first)["progress"] >= .99)
            point = json.loads(ipc("test", "appPoint", first, "foot"))
            assert point, geometry(first)
            move(surface["x"] - monitor["x"] + point[0], surface["y"] - monitor["y"] + point[1])
            until("preview " + edge, lambda: geometry(first)["preview"])
            if edge == "right":
                run("grim", "-o", first, str(out / "right-dock-preview.png"))
            move(700, 350)
            until("preview and dock retire", lambda: not states()[first]["revealed"])
        assert ipc("dock", "togglePin", first) == "true"
        until("session pin reserves only this output", lambda: states()[first]["sharedZone"] > 0 and states()[second]["pinned"])
        run("hyprctl", "dispatch", 'hl.dsp.focus({window="class:foot"})')
        fullscreen("set")
        until("fullscreen releases dock layer", lambda: not layer(first) and layer(second))
        assert ipc("dock", "peek", first, "2") == "true"
        until("temporary fullscreen override", lambda: layer(first) and states()[first]["revealed"])
        until("temporary override expires", lambda: not layer(first) and not states()[first]["temporary"])
        choose(first, "fullscreen", "show")
        until("fullscreen always visible", lambda: states()[first]["revealed"])
        choose(first, "fullscreen", "solitary")
        try:
            until("dock yields to solitary client", lambda: not layer(first) and int(next(m for m in monitors() if m["name"] == first)["solitary"], 16))
        except AssertionError:
            print("Solitary diagnostics", geometry(first), [(m["name"], m["solitaryBlockedBy"]) for m in monitors()])
            raise
        choose(first, "fullscreen", "hover")
        until("fullscreen hover ignores pin", lambda: layer(first) and not states()[first]["revealed"])
        ipc("test", "lock", "true")
        until("both displays clear", lambda: not layer(first) and not layer(second))
        assert ipc("dock", "peek", first, "60") == "false"
        ipc("test", "lock", "false")
        fullscreen("unset")
        until("session pin restored", lambda: states()[first]["sharedZone"] > 0)
        choose(first, "edge", "bottom")
        def perpendicular():
            m = next(m for m in monitors() if m["name"] == first)
            bar = next((l for l in layers()[first] if l["namespace"] == "quickshell:verticalBar"), None)
            return (bar and bar["h"] == m["height"] and m["reserved"][3] == geometry(first)["lane"]
                    and layer(first)["w"] == m["width"] - geometry(first)["bar"])
        until("perpendicular pinned dock keeps entire bar usable", perpendicular)
        run("hyprctl", "output", "remove", second)
        until("hot unplug", lambda: second not in states())
        run("hyprctl", "output", "create", "headless", second)
        until("hotplug restores saved layout", lambda: states().get(second, {}).get("sharedZone", 0) > 0)
        choose(second, "edge", "hidden")
        until("hide one display", lambda: not layer(second) and layer(first))
        config("dock.enable", False)
        until("master off releases both docks", lambda: not layer(first) and not layer(second))
        assert json.loads(settings.read_text())["preserve"] == 123
        problems = [line for line in (out / "shell.log").read_text().splitlines() if
                    ("Dock" in line or "TaskbarApps" in line) and any(word in line for word in ("ReferenceError", "TypeError", "Unable to assign", "Binding loop", "not available"))]
        assert not problems, problems[:12]
        print("PASS dock on four shared edges, real hover and previews, pin picker, independent outputs, fullscreen, solitary, temporary override, lock and hotplug", out)
    finally:
        pointer.close()
