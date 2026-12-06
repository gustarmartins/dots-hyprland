"""Test the three-tier editor against a disposable backend on an isolated display."""
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import tempfile
import time

from private_quickshell import private_shell

repo = Path(__file__).resolve().parents[1]
with tempfile.TemporaryDirectory(prefix="qs-tiers-") as tmp:
    root = Path(tmp)
    home = root / "home"
    home.mkdir()
    shell = root / "config/quickshell/ii"
    shutil.copytree(repo / "dots/.config/quickshell/ii", shell)
    config = root / "config/illogical-impulse/config.json"
    config.parent.mkdir()
    config.write_text('{"sidebar":{"quickToggles":{"memoryToolsEnabled":true}}}')
    directory = shell / "modules/common/Directories.qml"
    directory.write_text(directory.read_text().split("    // Cleanup on init")[0] + "}\n")
    rows = [dict(key=f"TIER{i}_{column}", label=column, value=100, type="int", unit="s", min=0, max=10000,
                 group=f"Automatic tier {i}") for i in range(1, 4) for column in ("INTERVAL", "IDLE_AGE", "BUDGET_MIB")]
    rows.append(dict(key="WRITEBACK_PASS_MIB", label="Per-pass allowance", value=16,
                     type="int", min=0, max=10000, group="Automatic writeback", unit="MiB"))
    (home/"scan").write_text(json.dumps(dict(ok=True, preferences=rows, operations=[], actions=[
        dict(id="compact-zram", label="Compact ZRAM", group="Reclaim", available=True),
        dict(id="gpu-evict", label="Evict VRAM", group="GPU", available=False)])))
    (shell / "scripts/memory-panel.py").write_text('''import json,sys
from pathlib import Path
file = Path.home()/"scan"
data = json.loads(file.read_text())
if sys.argv[1:] == ["run","compact-zram"]:
    data["message"] = "Fixture action selected"
    file.write_text(json.dumps(data))
elif sys.argv[1] != "status":
    assert sys.argv[1] == "set-policy"
    edits = json.loads(sys.argv[2])
    assert edits == {"TIER1_INTERVAL":{"before":100,"value":"350"},"TIER3_BUDGET_MIB":{"before":100,"value":"700"}}
    for row in data["preferences"]:
        if row["key"] in edits: row["value"] = int(edits[row["key"]]["value"])
    data["message"] = "Saved 2 changes"
    file.write_text(json.dumps(data))
print(json.dumps(data))
''')
    entry = shell / "tier-test.qml"
    entry.write_text('''import QtQuick
import QtQuick.Window
import QtTest
import Quickshell
import qs.services
import qs.modules.ii.sidebarRight.quickToggles
ShellRoot {
    Window {
        id: win
        width: 580; height: 1200; visible: true
        TestEvent { id: input }
        MemoryToolsPanel { id: panel; width: 560 }
        function find(n, name) {
            if (!n.visible) return null;
            if (n.objectName === name) return n;
            for (const c of n.children || []) { let hit=find(c,name); if (hit) return hit; }
            return null;
        }
        function type(field, digits) {
            field.forceActiveFocus();
            input.keyClick(Qt.Key_A, Qt.ControlModifier, 0);
            for (const digit of digits) input.keyClick(Qt.Key_0 + Number(digit),Qt.NoModifier,0);
        }
        Timer {
            running: true; repeat: true; interval: 120
            property int step: 0
            onTriggered: {
                if (MemoryTools.preferences.length === 0) return;
                if (step >= 3) {
                    const run = win.find(panel,"runMemoryAction-compact-zram"), other = win.find(panel,"runMemoryAction-gpu-evict");
                    if (step === 3 && run?.enabled && other && !other.enabled) { run.clicked(); step++; }
                    else if (step === 4 && MemoryTools.response === "Fixture action selected") {
                        console.log("TIER_UI_PASS"); stop();
                    }
                    return;
                }
                const first=win.find(panel,"autoField-TIER1_INTERVAL"), last=win.find(panel,"autoField-TIER3_BUDGET_MIB");
                if (!first || !last || !win.find(panel,"autoField-WRITEBACK_PASS_MIB")) return;
                const save=win.find(panel,"saveAutomaticPolicy");
                if (!step) {
                    for (const t of [1,2,3]) for (const key of ["INTERVAL","IDLE_AGE","BUDGET_MIB"])
                        if (!win.find(panel,"autoField-TIER"+t+"_"+key)) throw new Error("Tier field missing");
                    win.type(first,"350"); win.type(last,"700");
                    MemoryTools.update({preferences: MemoryTools.preferences.map(row => Object.assign({},row,{description:"updated"}))});
                    step++;
                } else if (step===1 && !MemoryTools.busy && first.text==="350" && last.text==="700" && save.enabled) {
                    save.clicked(); step++;
                } else if (step===2 && !MemoryTools.busy && MemoryTools.response==="Saved 2 changes" && !save.enabled) {
                    win.find(panel,"memoryPage-Run an action").clicked(); step++;
                }
            }
        }
    }
}''')
    launch, env = private_shell(root, home, entry)
    log = root/"log"
    with log.open("w") as stream:
        proc = subprocess.Popen(launch, env=env, stdout=stream, stderr=subprocess.STDOUT, start_new_session=True)
    try:
        end=time.monotonic()+20
        while proc.poll() is None and time.monotonic()<end:
            if "TIER_UI_PASS" in log.read_text(): break
            time.sleep(.12)
        text=log.read_text()
        assert "TIER_UI_PASS" in text and "TypeError:" not in text and "ReferenceError:" not in text, text[-5000:]
        print("PASS all nine inputs, writeback row, refresh-stable drafts, multi-field save and direct grouped actions")
    finally:
        if proc.poll() is None: os.killpg(proc.pid, signal.SIGTERM)
        proc.wait(timeout=5)
