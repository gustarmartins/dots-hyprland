"""Find the kernel backlight belonging to one active Wayland output."""
from pathlib import Path
import re
import sys


def backlight_for(output, screens, devices):
    # Some laptop drivers expose one platform backlight outside the DRM tree.
    embedded = [name for name in screens if re.fullmatch(r"(?:eDP|LVDS|DSI)-\d+(?:-\d+)*", name)]
    candidates = []
    for device in sorted(devices.iterdir()):
        parents = device.resolve().parents
        connector = next((m[1] for p in parents if (m := re.fullmatch(r"card\d+-(.+)", p.name))), None)
        if connector == output:
            return device
        if connector is None and embedded == [output] and not device.name.startswith("ddcci"):
            candidates.append(device)
    return candidates[0] if len(candidates) == 1 else None


if __name__ == "__main__":
    try:
        device = backlight_for(sys.argv[1], sys.argv[2:], Path("/sys/class/backlight"))
        if device:
            current = int((device / "brightness").read_text())
            maximum = int((device / "max_brightness").read_text())
            print("BACKLIGHT", device.name, current, maximum)
    except (OSError, ValueError):
        pass  # An output or driver can disappear during discovery.
