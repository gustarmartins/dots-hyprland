#!/usr/bin/env python3
"""Read the active helper's normal schema and edit one disposable manual preference in QS."""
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
source = Path(os.environ.get('MEMORY_QML_SOURCE', repo / 'dots/.config/quickshell/ii'))
with tempfile.TemporaryDirectory(prefix='qs-memory-real-') as tmp:
    root = Path(tmp)
    home = root / 'home'
    home.mkdir()
    shell = root / 'config/quickshell/ii'
    shutil.copytree(source, shell)
    direct = shell / 'modules/common/Directories.qml'
    direct.write_text(direct.read_text().split('    // Cleanup on init')[0] + '}\n')
    profile = root / 'config/illogical-impulse/config.json'
    profile.parent.mkdir()
    profile.write_text(Path(os.environ['MEMORY_TEST_LAYOUT']).read_text() if 'MEMORY_TEST_LAYOUT' in os.environ else '{}')
    # Only the copied adapter gets the system bus for systemctl is-active/status.
    # The QML process keeps its private session bus and an inaccessible system bus.
    backend = shell / 'scripts/memory-panel.py'
    backend.rename(backend.with_name('memory-adapter.py'))
    backend.write_text("""import os,sys
from pathlib import Path
args=sys.argv[1:]
assert args==['status'] or args==['set','AGE_IDLE','1234'],args
os.environ['DBUS_SYSTEM_BUS_ADDRESS']='unix:path=/run/dbus/system_bus_socket'
os.execv(sys.executable,[sys.executable,'-B',str(Path(__file__).with_name('memory-adapter.py')),*args])
""")
    entry = shell / 'memory-real.qml'
    shutil.copy2(repo / 'tests/fixtures/memory-adapter.qml', entry)
    launch, env = private_shell(root, home, entry)
    expected = json.loads(subprocess.check_output(['/usr/bin/python3','-B',backend,'status'], env=env))
    assert expected['ok'] and any(a['id']=='gpu-evict' for a in expected['actions'])
    expected_keys = [p['key'] for p in expected['preferences']]
    assert 'AGE_IDLE' in expected_keys
    env.update(EXPECTED_KEYS=json.dumps(expected_keys), EXPECTED_ACTIONS=json.dumps([a['id'] for a in expected['actions']]))
    log = root / 'log'
    with log.open('w') as out:
        proc = subprocess.Popen(launch, env=env, stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
    try:
        deadline = time.monotonic() + 28
        while proc.poll() is None and time.monotonic() < deadline:
            data = log.read_text()
            if any(s in data for s in ('ADAPTER_UI_PASS','ADAPTER_UI_FAIL','Failed to load configuration')):
                break
            time.sleep(.12)
        assert 'ADAPTER_UI_PASS' in log.read_text(), log.read_text()[-6000:]
        assert json.loads((root / 'config/memory-tools/panel.json').read_text())['AGE_IDLE'] == 1234
        print(f"PASS real Memory Tools adapter, {len(expected_keys)} preference keys, {len(expected['actions'])} actions, isolated idle age save/readback and watcher retirement")
    finally:
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGTERM)
            proc.wait(timeout=6)
