#!/usr/bin/env python3
"""Supervise a single wl-paste watcher per MIME type tied to the parent shell."""

import argparse
import ctypes
import fcntl
import os
from pathlib import Path
import re
import selectors
import signal
import stat
import subprocess
import sys
import time


PR_SET_PDEATHSIG = 1


def set_parent_death_signal() -> None:
    try:
        libc = ctypes.CDLL("libc.so.6", use_errno=True)
        libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM)
    except OSError:
        pass


def sanitize_name(value: str) -> str:
    return re.sub(r"[^a-zA-Z0-9_.-]+", "_", value).strip("_") or "default"


def read_proc_cmdline(pid: int) -> list[str]:
    try:
        raw = Path(f"/proc/{pid}/cmdline").read_bytes()
    except OSError:
        return []
    if not raw:
        return []
    return [part.decode("utf-8", errors="replace") for part in raw.split(b"\x00") if part]


def proc_uid(pid: int) -> int | None:
    try:
        return Path(f"/proc/{pid}").stat().st_uid
    except OSError:
        return None


def proc_env_var(pid: int, name: str) -> str | None:
    try:
        raw = Path(f"/proc/{pid}/environ").read_bytes()
    except OSError:
        return None
    prefix = f"{name}=".encode("utf-8")
    for entry in raw.split(b"\x00"):
        if entry.startswith(prefix):
            return entry[len(prefix):].decode("utf-8", errors="replace")
    return None


def is_matching_watcher(argv: list[str], mime_type: str, cliphist_bin: str, self_script: str) -> bool:
    if not argv:
        return False
    exe_name = Path(argv[0]).name
    if exe_name == "wl-paste":
        if not (
            "qs-cliphist-store" in argv
            and "--watch" in argv
            and "--type" in argv
            and any(argv[i] == "--type" and i + 1 < len(argv) and argv[i + 1] == mime_type for i in range(len(argv)))
        ):
            return False
        idx = argv.index("qs-cliphist-store")
        return idx + 1 < len(argv) and argv[idx + 1] == cliphist_bin
    try:
        script_match = len(argv) >= 2 and Path(argv[1]).resolve() == Path(self_script).resolve()
    except OSError:
        script_match = False
    if script_match:
        return (
            any(argv[i] == "--mime-type" and i + 1 < len(argv) and argv[i + 1] == mime_type for i in range(len(argv)))
            and any(argv[i] == "--cliphist" and i + 1 < len(argv) and argv[i + 1] == cliphist_bin for i in range(len(argv)))
        )
    return False


def terminate_stale_watchers(mime_type: str, cliphist_bin: str, self_script: str) -> None:
    my_pid = os.getpid()
    my_uid = os.getuid()
    my_runtime_dir = os.environ.get("XDG_RUNTIME_DIR")
    targets: list[int] = []
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        pid = int(entry)
        if pid == my_pid:
            continue
        if proc_uid(pid) != my_uid:
            continue
        if my_runtime_dir and proc_env_var(pid, "XDG_RUNTIME_DIR") != my_runtime_dir:
            continue
        argv = read_proc_cmdline(pid)
        if is_matching_watcher(argv, mime_type, cliphist_bin, self_script):
            targets.append(pid)

    if not targets:
        return

    for pid in targets:
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass

    deadline = time.monotonic() + 0.5
    while targets and time.monotonic() < deadline:
        remaining: list[int] = []
        for pid in targets:
            if Path(f"/proc/{pid}").exists():
                remaining.append(pid)
        targets = remaining
        if targets:
            time.sleep(0.02)

    for pid in targets:
        try:
            os.kill(pid, signal.SIGKILL)
        except OSError:
            pass


def acquire_lock(mime_type: str):
    runtime_dir = Path(os.environ.get("XDG_RUNTIME_DIR") or f"/tmp/qs-{os.getuid()}")
    runtime_dir.mkdir(parents=True, exist_ok=True)
    lock_path = runtime_dir / f"qs-cliphist-{sanitize_name(mime_type)}.lock"
    lock_file = open(lock_path, "a+")
    for _ in range(25):
        try:
            fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
            lock_file.seek(0)
            lock_file.truncate()
            lock_file.write(f"{os.getpid()}\n")
            lock_file.flush()
            return lock_file
        except BlockingIOError:
            time.sleep(0.04)
    fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX)
    lock_file.seek(0)
    lock_file.truncate()
    lock_file.write(f"{os.getpid()}\n")
    lock_file.flush()
    return lock_file


def stop_child(proc: subprocess.Popen) -> None:
    if proc.poll() is not None:
        return
    try:
        proc.terminate()
        proc.wait(timeout=0.5)
    except (OSError, subprocess.TimeoutExpired):
        try:
            proc.kill()
            proc.wait(timeout=0.5)
        except (OSError, subprocess.TimeoutExpired):
            pass


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--mime-type", required=True)
    parser.add_argument("--cliphist", required=True)
    args = parser.parse_args()

    self_script = os.path.abspath(__file__)
    terminate_stale_watchers(args.mime_type, args.cliphist, self_script)
    lock_file = acquire_lock(args.mime_type)

    wl_cmd = [
        "wl-paste",
        "--type",
        args.mime_type,
        "--watch",
        "bash",
        "-c",
        '"$1" store && printf "stored\\n"',
        "qs-cliphist-store",
        args.cliphist,
    ]
    proc = subprocess.Popen(
        wl_cmd,
        stdin=subprocess.DEVNULL,
        stdout=subprocess.PIPE,
        stderr=sys.stderr,
        preexec_fn=set_parent_death_signal,
    )

    stopping = False

    def handle_signal(_signum, _frame):
        nonlocal stopping
        stopping = True
        stop_child(proc)

    signal.signal(signal.SIGTERM, handle_signal)
    signal.signal(signal.SIGINT, handle_signal)

    stdin_fd = sys.stdin.fileno()
    stdin_mode = os.fstat(stdin_fd).st_mode
    watch_stdin = stat.S_ISFIFO(stdin_mode) or stat.S_ISSOCK(stdin_mode)

    sel = selectors.DefaultSelector()
    assert proc.stdout is not None
    child_fd = proc.stdout.fileno()
    os.set_blocking(child_fd, False)
    sel.register(child_fd, selectors.EVENT_READ, data="child")
    if watch_stdin:
        os.set_blocking(stdin_fd, False)
        sel.register(stdin_fd, selectors.EVENT_READ, data="stdin")

    pending_out = bytearray()
    exit_code = 0

    try:
        while not stopping:
            events = sel.select(timeout=1.0)
            for key, _ in events:
                if key.data == "stdin":
                    try:
                        chunk = os.read(stdin_fd, 4096)
                    except OSError:
                        chunk = b""
                    if not chunk:
                        # Parent shell closed our stdin pipe (crash, exec-restart, or teardown).
                        stopping = True
                        break
                elif key.data == "child":
                    try:
                        chunk = os.read(child_fd, 4096)
                    except OSError:
                        chunk = b""
                    if not chunk:
                        stopping = True
                        exit_code = proc.poll() or 0
                        break
                    pending_out.extend(chunk)
                    while b"\n" in pending_out:
                        nl = pending_out.index(b"\n")
                        line = bytes(pending_out[: nl + 1])
                        del pending_out[: nl + 1]
                        try:
                            sys.stdout.buffer.write(line)
                            sys.stdout.buffer.flush()
                        except BrokenPipeError:
                            stopping = True
                            break
            if proc.poll() is not None and not events:
                exit_code = proc.returncode or 0
                break
    finally:
        sel.close()
        stop_child(proc)
        if pending_out and not stopping:
            try:
                sys.stdout.buffer.write(bytes(pending_out))
                sys.stdout.buffer.flush()
            except BrokenPipeError:
                pass
        try:
            lock_file.close()
        except OSError:
            pass

    return exit_code


if __name__ == "__main__":
    sys.exit(main())
