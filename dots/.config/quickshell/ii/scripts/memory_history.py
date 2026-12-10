"""Local bounded receipts shared by Memory Tools, its terminal commands and CryoManager."""
from html import unescape
import json
import os
from pathlib import Path
import re
import stat
import tempfile
import time

from memory_preferences import locked
from memory_results import describe

LIMIT = 64
MAX_BYTES = 256 * 1024
FILE = Path(os.getenv('XDG_STATE_HOME') or Path.home()/'.local/state')/'cryomanager/memory-actions/completions.json'


def read(path):
    try:
        stream = os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), 'rb')
    except FileNotFoundError:
        return []
    with stream:
        info = os.fstat(stream.fileno())
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.geteuid() or info.st_size > MAX_BYTES:
            raise ValueError('Invalid memory action history file')
        body = stream.read(MAX_BYTES + 1)
    if len(body) > MAX_BYTES:
        raise ValueError('Memory action history exceeds its size limit')
    data = json.loads(body)
    if not isinstance(data, dict) or data.get('version') != 1 or not isinstance(data.get('events'), list):
        raise ValueError('Unrecognized memory action history')
    events = data['events']
    if len(events) > LIMIT or any(not isinstance(e, dict) or not isinstance(e.get('id'), str) or
                                   not isinstance(e.get('title'), str) or not isinstance(e.get('detail'), str) or
                                   type(e.get('unix')) is not int for e in events):
        raise ValueError('Invalid memory action receipt')
    return events


def result(token, action, before, after, output, outcome, code, origin, command):
    title, detail = describe(action, before, after, output, outcome)
    plain = unescape(re.sub(r'<font color="#[0-9a-f]{6}">|</font>', '', detail))
    plain = '\n'.join(''.join(c for c in line if c.isprintable()) for line in plain.splitlines())
    request = ' '.join([Path(command[0]).name, *command[1:]]) if command else action
    detail = plain.encode('utf-8')[:1200].decode('utf-8', errors='ignore')
    return dict(id='manual-memory/'+token, category='Manual memory', title=title,
                detail=detail+'\n'+origin+' · '+request[:160]+f' · exit {code}',
                boot=Path('/proc/sys/kernel/random/boot_id').read_text().strip(), unix=int(time.time()),
                uptimeMs=time.clock_gettime_ns(time.CLOCK_BOOTTIME)//1000000,
                source='Memory Tools', outcome=outcome, exitCode=code, action=action)


def save(event, path=None):
    path = FILE if path is None else path
    with locked(path.parent):
        rows = [e for e in read(path) if e['id'] != event['id']]
        rows.insert(0, event)
        with tempfile.NamedTemporaryFile(dir=path.parent, mode='w', encoding='utf-8', delete=False) as tmp:
            try:
                json.dump(dict(version=1, events=rows[:LIMIT]), tmp, ensure_ascii=False, separators=(',', ':'))
                tmp.flush()
                os.fsync(tmp.fileno())
                os.replace(tmp.name, path)
                directory = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
                try:
                    os.fsync(directory)
                finally:
                    os.close(directory)
            finally:
                Path(tmp.name).unlink(missing_ok=True)
