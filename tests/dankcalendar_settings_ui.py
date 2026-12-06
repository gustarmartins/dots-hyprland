"""Exercise the Time & date controls on private X and D-Bus with fixture services."""
import os
from pathlib import Path
import tempfile

# Use the actual calendar helper with fake external commands, including for Off.
commands = tempfile.TemporaryDirectory(prefix="dankcalendar-fixture-")
bin_dir = Path(commands.name)
dispatcher = bin_dir / "fixture"
dispatcher.write_text('''#!/usr/bin/python3
import json, sys
from pathlib import Path
app = "com.danklinux.dankcalendar"
state_file = Path.home() / "calendar-fixture.json"
state = json.loads(state_file.read_text())
cmd, args = Path(sys.argv[0]).name, sys.argv[1:]
if cmd == "flatpak":
    if args == ["info", app]: sys.exit(0 if state["installed"] else 1)
    if args == ["ps", "--columns=application"]: print(app if state["running"] else "")
    elif args == ["kill", app]: state["running"] = False
    else: sys.exit(2)
elif cmd == "systemctl":
    assert args[0] == "--user"
    if args[1] == "show":
        print("LoadState=" + ("loaded" if state["unit"] else "not-found"))
        print("UnitFileState=" + ("enabled" if state["login"] else "disabled"))
        print("ActiveState=" + ("active" if state["active"] else "inactive"))
        sys.exit(0)
    if args[1] == "enable":
        if not state["unit"]: assert Path(args[-1]).is_file()
        state["unit"] = state["login"] = True
    elif args[1] == "start":
        if state.get("failStart"): sys.exit("Calendar startup failed")
        state["active"] = state["running"] = True
    elif args[1] == "disable":
        state["login"] = False
        if "--now" in args: state["active"] = False
    elif args[1] == "stop": state["active"] = False
    else: sys.exit(2)
state_file.write_text(json.dumps(state))
''')
dispatcher.chmod(0o755)
for name in ("systemctl", "flatpak"):
    (bin_dir / name).symlink_to(dispatcher)
os.environ["PATH"] = str(bin_dir) + ":" + os.environ["PATH"]

source = Path(__file__).with_name("settings_ui.py")
exec(compile(source.read_text().split("\ntry:\n    until(", 1)[0], str(source), "exec"), globals())
fixture = OUT / "calendar-fixture.json"
fixture.write_text(json.dumps(dict(installed=False, unit=False, login=False, active=False, running=False)))
prefs = OUT / "config/illogical-impulse/dankcalendar.conf"


def state():
    return json.loads(fixture.read_text())


def change(**updates):
    fixture.write_text(json.dumps(dict(state(), **updates)))


def row(key):
    return json.loads(call("test", "locate", "toggle:dankCalendar." + key))


def set_switch(key, wanted):
    until(lambda: row(key) and row(key)["enabled"])
    assert row(key)["checked"] != wanted
    click("toggle:dankCalendar." + key)
    until(lambda: row(key) and row(key)["enabled"] and row(key)["checked"] == wanted)


try:
    until(lambda: json.loads(call("settings", "status"))["ready"])
    call("settings", "open", "general")
    until(lambda: row("enabled") and not row("enabled")["enabled"])
    assert not prefs.exists() and row("login") is None
    change(installed=True)
    call("settings", "open", "design")
    call("settings", "search", "dankcalendar")
    set_switch("enabled", True)
    assert not state()["running"] and not state()["login"]
    set_switch("shortcuts", False)
    assert "shortcuts=no" in prefs.read_text()
    change(failStart=True)
    click("toggle:dankCalendar.login")
    until(lambda: state()["unit"] and not state()["login"] and row("login")["enabled"] and not row("login")["checked"])
    change(failStart=False)
    set_switch("login", True)
    assert state()["running"] and state()["login"]
    set_switch("enabled", False)
    until(lambda: row("shortcuts") is None and row("login") is None)
    assert not state()["active"] and not state()["running"] and not state()["login"]
    assert "enabled=no" in prefs.read_text()
    assert config.read_bytes() == initial_bytes
    print("PASS: Time & date and search, optional Flatpak, shortcuts, opt-in login, startup failure, master off")
except Exception:
    print("Fixture", state(), "login switch", row("login"), flush=True)
    print((OUT / "settings.log").read_text()[-4500:], flush=True)
    raise
finally:
    process.terminate()
    process.wait(timeout=10)
    log.close()
    commands.cleanup()
