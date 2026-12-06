"""Exercise the real tuning panel with a private scan and no system actions."""
import json
import os
import signal
import time
from pathlib import Path
import shutil
import subprocess
import tempfile

from private_quickshell import private_shell


repo = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="qs-tuning-") as tmp:
    root = Path(tmp)
    home = root / "home"
    helpers = home / ".local/bin"
    helpers.mkdir(parents=True)
    shell = root / "config/quickshell/ii"
    shutil.copytree(repo / "dots/.config/quickshell/ii", shell)
    directories = shell / "modules/common/Directories.qml"
    directories.write_text(directories.read_text().split("    // Cleanup on init")[0] + "}\n")
    fixture = dict(system=dict(kernel="fixture", pipewireRt="stopped", systemActionsAvailable=False),
                   summary=dict(applied=1, total=2), tweaks=[])
    for status in ("applied", "partial"):
        fixture["tweaks"].append(dict(id=status, category="audio", title=status, status=status,
                                     summary="Fixture", why="Fixture detail", scope="system",
                                     source="Fixture", current="current", target="profile",
                                     canApply=True, canRevert=False, rebootRequired=False, reloginRequired=False))
    (home / "scan.json").write_text(json.dumps(fixture))
    (helpers / "tweaksctl").write_text(
        'import sys\nfrom pathlib import Path\nassert sys.argv[1:] == ["scan"]\n'
        'print((Path.home() / "scan.json").read_text())\n')
    entry = shell / "tuning-test.qml"
    entry.write_text("""import QtQuick
import QtQuick.Window
import Quickshell
import "modules/settings" as Settings

ShellRoot {
    Window {
        id: window
        width: 1000; height: 900; visible: true
        Settings.MustHaveTweaks { id: page; width: 920 }
        function find(node, key, value) {
            if (node[key] === value && node.visible) return node;
            for (const child of node.children ?? []) {
                let found = find(child, key, value);
                if (found) return found;
            }
            return null;
        }
        Timer {
            running: true; repeat: true; interval: 50
            property int step: 0
            onTriggered: {
                if (!page.report) return;
                const apply = window.find(page, "text", "Apply");
                if (!apply) return;
                if (apply.enabled || window.find(page, "objectName", "tweaksApplyAll"))
                    throw new Error("Unexpected system or bulk action");
                if (!step) {
                    if (page.filteredTweaks.length !== 2 || !window.find(page, "text", "Detected")) return;
                    page.missingOnly = true;
                    step++;
                } else if (page.filteredTweaks.length === 1 && page.filteredTweaks[0].id === "partial") {
                    page.toggleExpanded("partial");
                    if (!window.find(page, "text", "Fixture detail")) return;
                    console.log("TUNING_UI_PASS");
                    stop();

                }
            }
        }
    }
}""")
    launch, env = private_shell(root, home, entry)
    log = root / "shell.log"
    with log.open("w") as out:
        process = subprocess.Popen(launch, env=env, stdout=out, stderr=subprocess.STDOUT,
                                   start_new_session=True)
    try:
        deadline = time.monotonic() + 15
        while process.poll() is None and time.monotonic() < deadline:
            if "TUNING_UI_PASS" in log.read_text():
                break
            time.sleep(0.1)
        output = log.read_text()
        assert "TUNING_UI_PASS" in output, output[-4000:]
        assert "ReferenceError:" not in output and "TypeError:" not in output, output[-4000:]
    finally:
        if process.poll() is None:
            os.killpg(process.pid, signal.SIGTERM)
        process.wait(timeout=5)
    print("PASS: detection, filtered cards, details and unavailable privileged controls")
