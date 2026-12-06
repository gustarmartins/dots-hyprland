#!/usr/bin/env python3
"""Control the optional DankCalendar Flatpak and its desktop shortcuts."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

APP = "com.danklinux.dankcalendar"
UNIT = "dankcalendar-flatpak.service"
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config")
PREFS = CONFIG / "illogical-impulse" / "dankcalendar.conf"
ENABLED_UNIT = CONFIG / "systemd/user/graphical-session.target.wants" / UNIT


def run(*args, check=True):
    result = subprocess.run(args, text=True, capture_output=True, timeout=15)
    if check and result.returncode:
        raise RuntimeError(result.stderr.strip() or f"{args[0]} exited with status {result.returncode}")
    return result


def preferences():
    # Existing installations can have a login service predating the switches.
    try:
        lines = PREFS.read_text().splitlines()
    except FileNotFoundError:
        return ENABLED_UNIT.is_file(), True
    return "enabled=yes" in lines, "shortcuts=no" not in lines


def save(enabled, shortcuts):
    with tempfile.NamedTemporaryFile(mode="w", dir=PREFS.parent, delete=False) as temp:
        temp.write("enabled=" + ("yes" if enabled else "no") + "\n")
        temp.write("shortcuts=" + ("yes" if shortcuts else "no") + "\n")
    try:
        os.replace(temp.name, PREFS)
    finally:
        Path(temp.name).unlink(missing_ok=True)


def service():
    result = run("systemctl", "--user", "show", UNIT, "-p", "LoadState", "-p",
                 "ActiveState", "-p", "UnitFileState", check=False)
    props = dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)
    if "LoadState" not in props:
        raise RuntimeError(result.stderr.strip() or "Could not read the user service.")
    return props


def status():
    enabled, shortcuts = preferences()
    unit = service()
    login = unit.get("UnitFileState") in ("enabled", "enabled-runtime")
    active = unit.get("ActiveState") in ("active", "activating", "reloading")
    installed = bool(shutil.which("flatpak") and run("flatpak", "info", APP, check=False).returncode == 0)
    return dict(enabled=enabled or login or active, shortcuts=shortcuts, login=login,
                active=active, installed=installed)


def sync_shortcuts():
    if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        # A custom layout can omit our bindings entirely.
        result = run("hyprctl", "eval",
                     'local calendar = package.loaded["hyprland.dankcalendar"]; if calendar then calendar.sync() end')
        if result.stdout.strip() != "ok":
            raise RuntimeError(result.stdout.strip() or "Could not update the calendar shortcuts.")


def set_login(wanted, unit):
    already_enabled = unit.get("UnitFileState") in ("enabled", "enabled-runtime")
    if not wanted:
        if already_enabled:
            run("systemctl", "--user", "disable", "--now", UNIT)
        elif unit.get("ActiveState") in ("active", "activating", "reloading"):
            run("systemctl", "--user", "stop", UNIT)
        return
    # Reuse an existing user unit. Link the shipped unit only on explicit opt-in.
    source = str(Path(__file__).with_name(UNIT).resolve()) if unit["LoadState"] == "not-found" else UNIT
    run("systemctl", "--user", "enable", source)
    try:
        run("systemctl", "--user", "start", UNIT)
    except (RuntimeError, subprocess.TimeoutExpired):
        if not already_enabled:
            run("systemctl", "--user", "disable", UNIT)
        raise


def running_flatpak():
    return APP in run("flatpak", "ps", "--columns=application").stdout.split()


def set_option(key, wanted):
    state = status()
    if wanted and not state["installed"]:
        raise ValueError("Install the DankCalendar Flatpak to enable this option.")
    if key != "enabled" and not state["enabled"]:
        raise ValueError("Enable DankCalendar first.")
    if key == "login":
        set_login(wanted, service())
        return
    enabled = wanted if key == "enabled" else state["enabled"]
    shortcuts = wanted if key == "shortcuts" else state["shortcuts"]
    save(enabled, shortcuts)
    try:
        if not enabled:
            set_login(False, service())
            if state["installed"] and running_flatpak():
                result = run("flatpak", "kill", APP, check=False)
                if result.returncode and running_flatpak():
                    raise RuntimeError(result.stderr.strip() or "DankCalendar is still running.")
    finally:
        sync_shortcuts()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    actions.add_parser("status")
    change = actions.add_parser("set")
    change.add_argument("key", choices=("enabled", "shortcuts", "login"))
    change.add_argument("value", choices=("on", "off"))
    args = parser.parse_args()
    if args.action == "set":
        PREFS.parent.mkdir(parents=True, exist_ok=True)
        with PREFS.with_suffix(".lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            set_option(args.key, args.value == "on")
    print(json.dumps(status()))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        sys.exit(str(error))
