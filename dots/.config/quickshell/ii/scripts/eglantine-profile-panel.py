#!/usr/bin/python3
"""Read and control the installed Eglantine VMscope profile for Super+I."""
import json
from pathlib import Path
import subprocess
import sys
import time


UNIT = "eglantine-vmscope.service"
HELPER = Path("/usr/local/libexec/eglantine-vmscope")


def control_lines(controls):
    labels = {"min_ttl_ms": ("MGLRU minimum age", " ms"), "page-cluster": ("Swap page cluster", ""),
              "compaction_proactiveness": ("Proactive compaction", "")}
    lines = []
    for key, values in controls.items():
        if key in labels:
            label, unit = labels[key]
        elif key.endswith(".scope"):
            label, unit = "CPU weight (" + Path(key).name + ")", ""
        else:
            continue
        actual, target = values.get("effective"), values.get("selected")
        line = label + " · " + (str(actual) + unit if actual is not None else "unavailable")
        if target is not None and actual != target:
            line += " · profile target " + str(target) + unit
        if values.get("ownerChanged"):
            line += " · VMscope yielded after an independent change"
        lines.append(line)
    return lines


def request(data):
    action = data["action"]
    if not HELPER.is_file():
        if action == "status":
            return {"installed": False}
        raise ValueError("The Eglantine VMscope profile is not installed.")
    if action in ("enabled", "vm", "cpu"):
        enabled = data["value"]
        if type(enabled) is not bool:
            raise ValueError("Expected an on or off selection.")
        args = (["/usr/bin/systemctl", "enable" if enabled else "disable", "--now", UNIT] if action == "enabled"
                else [str(HELPER), "feature", action, "on" if enabled else "off"])
        change = subprocess.run(["/usr/bin/sudo", "-n", *args], capture_output=True, text=True, timeout=15)
        if change.returncode:
            raise ValueError(change.stderr.strip() or "VMscope could not apply this choice.")
    elif action != "status":
        raise ValueError("Unknown profile action.")
    raw = subprocess.check_output(["/usr/bin/systemctl", "show", UNIT, "-p", "ActiveState,UnitFileState"], text=True, timeout=4)
    unit = dict(line.split("=", 1) for line in raw.splitlines() if "=" in line)
    state = json.loads(subprocess.check_output([HELPER, "status"], timeout=4))
    fresh = 0 <= time.time() - state.get("checkedUnix", 0) < 20
    return {"installed": True, "enabled": unit.get("UnitFileState") == "enabled", "service": unit.get("ActiveState"),
            "tier": state.get("tier") if fresh else None, "playing": bool(fresh and state.get("active")),
            "armed": bool(fresh and state.get("armed")), "options": state.get("options", {}),
            "controlLines": control_lines(state.get("controls", {})) if fresh else []}


if __name__ == "__main__":
    try:
        print(json.dumps(request(json.load(sys.stdin))))
    except (KeyError, OSError, ValueError, TypeError, subprocess.SubprocessError) as error:
        print(json.dumps({"error": str(error)}))
        sys.exit(1)
