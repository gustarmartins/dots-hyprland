"""Upgrade only the two stock calendar bindings in a preserved custom layout."""
from pathlib import Path
import sys

STOCK = (
    b'hl.bind("SUPER + CTRL + C", hl.dsp.exec_cmd("flatpak run com.danklinux.dankcalendar"),\n'
    b'    { description = "Calendar: Open DankCalendar" })',
    b'hl.bind("SUPER + CTRL + SHIFT + C", hl.dsp.exec_cmd("flatpak run com.danklinux.dankcalendar show --view agenda"),\n'
    b'    { description = "Calendar: Open agenda view" })',
)


def migrate(path):
    if not path.is_file():
        return
    content = path.read_bytes()
    updated = content
    for binding in STOCK:
        if content.count(binding) == 1:
            updated = updated.replace(binding, binding.replace(b'hl.bind', b'require("hyprland.dankcalendar").bind', 1))
    if updated != content:
        path.write_bytes(updated)


if __name__ == "__main__":
    migrate(Path(sys.argv[1]))
