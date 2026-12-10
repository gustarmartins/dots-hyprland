#!/usr/bin/env python3
"""Drive the Memory Tools tiles and settings against a disposable operation store."""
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
with tempfile.TemporaryDirectory(prefix='qs-memory-ui-') as work:
    root = Path(work)
    home = root / 'home'
    home.mkdir()
    shell = root / 'config/quickshell/ii'
    shutil.copytree(Path(os.environ.get('MEMORY_QML_SOURCE', repo / 'dots/.config/quickshell/ii')), shell)
    profile = root / 'config/illogical-impulse/config.json'
    profile.parent.mkdir(parents=True)
    profile.write_text(Path(os.environ['MEMORY_TEST_LAYOUT']).read_text() if 'MEMORY_TEST_LAYOUT' in os.environ else '{}')
    directories = shell / 'modules/common/Directories.qml'
    directories.write_text(directories.read_text().split('    // Cleanup on init')[0] + '}\n')
    (home / '.local/bin').mkdir(parents=True)
    helper = home / '.local/bin/memory-tools.sh'
    helper.write_text('#!/bin/sh\ncase "$1" in gpu-status|writeback-status|recompress-status) ;; *) exit 1;; esac\necho "2 GiB / 8 GiB"\n')
    helper.chmod(0o755)
    backend = shell / 'scripts/memory-panel.py'
    backend.write_text("""from pathlib import Path
import json,sys
home=Path.home()
p=home/'store.json'
state=json.loads(p.read_text())
args=sys.argv[1:]
if args != ['status']:
    with (home/'calls').open('a') as f: print(json.dumps(args),file=f)
    if args[0]=='set':
        item=next(x for x in state['preferences'] if x['key']==args[1])
        item['value']=args[2]
        state['message']='Saved '+item['key']
    elif args[0]=='run':
        item=next(x for x in state['actions'] if x['id']==args[1] and x['available'])
        state['operations'].append(dict(id='test-op-42', action=item['id'],label=item['label'], canCancel=True,state='running'))
        state['message']='Started '+item['label']
    elif args==['cancel','test-op-42']:
        state['operations']=[op for op in state['operations'] if op['id']!=args[1]]
        state['message']='Cancellation confirmed'
        state['recent']=[dict(unix=1796930000,title='Fixture writeback cancelled',detail='Partial result · exit 130')]
    else: raise ValueError(args)
    p.write_text(json.dumps(state))
print(json.dumps(state))
""")
    prefs = [dict(key='PASS', label='Budget per pass', type='int', value=256, min=1, max=8192, unit='MiB', group='Writeback'),
             dict(key='PAGES', label='Page type', type='enum', value='idle', choices=['idle','huge_idle','incompressible'], group='Writeback'),
             dict(key='AUTO', label='Automatic recompression', type='bool', value=0, group='Recompression')]
    actions = [dict(id='writeback-incompressible',label='Write incompressible pages',group='Writeback',available=True),
               dict(id='gpu-evict',label='Evict VRAM',group='GPU',available=True),
               dict(id='recompress-run',label='Recompress idle pages',group='Recompress',available=True),
               dict(id='compact-zram',label='Compact ZRAM',group='Compact',available=True),
               dict(id='drop-caches',label='Drop caches',group='Caches',available=True)]
    (home / 'store.json').write_text(json.dumps(dict(ok=True, preferences=prefs, actions=actions, operations=[])))
    entry = shell / 'memory-test.qml'
    shutil.copyfile(repo / 'tests/fixtures/memory-panel.qml', entry)
    launch, env = private_shell(root, home, entry)
    log = root / 'log'
    with log.open('w') as out:
        proc = subprocess.Popen(launch, env=env, stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
    try:
        deadline = time.monotonic() + 60
        while proc.poll() is None and time.monotonic() < deadline:
            data = log.read_text()
            if any(token in data for token in ('MEMORY_UI_PASS','MEMORY_FAIL','Failed to load configuration')):
                break
            time.sleep(.12)
        data = log.read_text()
        assert 'MEMORY_UI_PASS' in data, data[-7500:]
        calls = [json.loads(line) for line in (home / 'calls').read_text().splitlines()]
        expected = [['set','PASS','512'], ['set','PAGES','incompressible'], ['set','AUTO','1']]
        for action in ('gpu-evict','writeback-incompressible','recompress-run','compact-zram','drop-caches'):
            expected.extend([['run',action], ['cancel','test-op-42']])
        assert calls == expected, calls
        print('PASS isolated Memory Tools tile, policy dialog, typed preferences, bounds, five action families, tile cancellation, master switch, settings search and watcher retirement')
    finally:
        if proc.poll() is None:
            os.killpg(proc.pid, signal.SIGTERM)
            proc.wait(timeout=6)
