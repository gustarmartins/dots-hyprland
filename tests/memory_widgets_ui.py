#!/usr/bin/env python3
"""Exercise the real memory tile models with isolated helpers, home and D-Bus."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from private_quickshell import private_shell

REPO = Path(__file__).resolve().parents[1]
SHELL = Path(os.environ.get('MEMORY_QML_SOURCE', REPO / 'dots/.config/quickshell/ii'))
MODELS = SHELL / 'modules/common/models/quickToggles'
TILES = ['ZramRecompress', 'ZramWriteback', 'ZramAlgo', 'MemoryMode',
         'MemoryCompact', 'MemoryDropCaches', 'GpuMemory']
HELPERS = ['memory-tools.sh', 'memory-mode.sh', 'zram-algo-mode.sh']
EXPECTED = {
    'memory-tools.sh recompress-status', 'memory-panel run recompress-run',
    'memory-panel run recompress-cycle', 'memory-panel writeback-tile',
    'memory-panel run writeback-all',
    'memory-panel run compact-memory', 'memory-panel run compact-zram',
    'memory-panel run drop-caches', 'memory-tools.sh gpu-status',
    'memory-panel run gpu-report', 'memory-panel run gpu-evict',
    'memory-mode.sh get_state', 'memory-mode.sh report', 'memory-mode.sh toggle',
    'zram-algo-mode.sh status', 'zram-algo-mode.sh next', 'zram-algo-mode.sh live',
}

for legacy in (False, True):
    with tempfile.TemporaryDirectory(prefix='memory-widgets-') as tmp:
        root = Path(tmp)
        config = root / 'config'
        model_dir = config / 'modules/common/models/quickToggles'
        model_dir.mkdir(parents=True)
        (config / 'Stub.qml').write_text('import QtQuick\nQtObject {}\n')
        for name in ['QuickToggleModel'] + [t + 'Toggle' for t in TILES]:
            shutil.copy2(MODELS / (name + '.qml'), model_dir)
        for name in ('services', 'modules/common', 'modules/common/functions', 'modules/common/widgets'):
            folder = config / name
            folder.mkdir(parents=True, exist_ok=True)
            (folder / 'Stub.qml').write_text('import QtQuick\nQtObject {}\n')
        (config / 'services/Translation.qml').write_text(
            'pragma Singleton\nimport Quickshell\nSingleton { function tr(s) { return s; } }\n')
        shutil.copy2(SHELL/'services/MemoryTools.qml', config/'services/MemoryTools.qml')
        (config/'modules/common/Config.qml').write_text(
            'pragma Singleton\nimport Quickshell\nSingleton { property var options: ({sidebar:{quickToggles:{memoryToolsEnabled:true}}}) }')
        script = config/'scripts/memory-panel.py'
        script.parent.mkdir()
        selection = dict(ok=True, label='Auto · bypasses guarded quota' if legacy else 'Idle · 47 s',
                         rescue=legacy, capReached=True, allowance='Guarded boot allowance spent.',
                         request=['run', 'writeback-auto'] if legacy else ['run', 'writeback-idle', '47'])
        (root/'writeback.json').write_text(json.dumps(selection))
        script.write_text('''from pathlib import Path
import json,sys
home=Path.home()
args=sys.argv[1:]
with (home/'calls').open('a') as stream: print('panel memory-panel', *args, file=stream)
if args == ['writeback-tile']:
    print((home/'writeback.json').read_text())
    raise SystemExit
assert 2 <= len(args) <= 3 and args[0]=='run', args
if args[1]=='recompress-cycle': (home/'mode').write_text('tier2')
print(json.dumps(dict(ok=True,preferences=[],actions=[],operations=[])))
''')
        for directory in ('runtime', 'bin', '.local/bin', 'cache'):
            (root / directory).mkdir(parents=True, mode=0o700)
        shim = '''#!/bin/bash
printf '%s %s %s\\n' ORIGIN "${0##*/}" "$*" >> "$HOME/calls"
case "${0##*/}:$1" in
 memory-tools.sh:recompress-status) cat "$HOME/mode" 2>/dev/null || echo tier1 ;;
 memory-tools.sh:recompress-cycle) echo tier2 > "$HOME/mode" ;;
 memory-tools.sh:gpu-status) echo 'GPU fixture' ;;
 memory-mode.sh:get_state) echo off ;;
 zram-algo-mode.sh:status) echo 'lz4 + zstd:3/zstd:9/zstd:15 + disk' ;;
esac
exit 0
'''
        for helper in HELPERS:
            for directory, origin in [('bin', 'system')] + ([('.local/bin', 'legacy')] if legacy else []):
                file = root / directory / helper
                file.write_text(shim.replace('ORIGIN', origin))
                file.chmod(0o755)
        declarations = '\n'.join(f'{tile}Toggle {{ id: tile{i} }}' for i, tile in enumerate(TILES))
        actions = '\n'.join(f'tile{i}.mainAction(); if (tile{i}.altAction) tile{i}.altAction();' for i in range(len(TILES)))
        (config / 'shell.qml').write_text('''import QtQuick
import Quickshell
import qs.modules.common.models.quickToggles
ShellRoot {
''' + declarations + '''
Timer { interval: 900; running: true; onTriggered: {
 console.log("MEMORY_INITIAL " + JSON.stringify([tile0.statusText,tile1.statusText,tile2.statusText,tile3.statusText,tile6.statusText]));
 console.log("WRITEBACK_PREVIEW " + JSON.stringify([tile1.name,tile1.toggled,tile1.tooltipText]));
''' + actions + '''
} }
Timer { interval: 1300; running: true; onTriggered: {
 tile2.algoState="busy";
 Qt.callLater(() => {
  console.log("MEMORY_ZRAM_BUSY " + JSON.stringify([tile2.statusText,tile2.toggled]));
  tile2.algoState="unknown";
  Qt.callLater(() => console.log("MEMORY_ZRAM_UNKNOWN " + JSON.stringify([tile2.statusText,tile2.toggled])));
 });
} }
Timer { interval: 2400; running: true; onTriggered: {
 console.log("MEMORY_FINAL " + tile0.statusText); Qt.quit();
} }
}
''')
        launch, env = private_shell(root, root, config/'shell.qml')
        env['PATH'] = str(root/'bin') + ':/usr/bin'
        result = subprocess.run(launch, env=env, text=True, capture_output=True, timeout=12)
        output = result.stdout + result.stderr
        assert result.returncode == 0, output
        initial = next(line.split('MEMORY_INITIAL ', 1)[1] for line in output.splitlines() if 'MEMORY_INITIAL ' in line)
        assert json.loads(initial) == ['tier1', selection['label'],
            'lz4 + zstd:3/zstd:9/zstd:15 + disk', 'Disk swap · off', 'GPU fixture'], output
        preview = next(line.split('WRITEBACK_PREVIEW ', 1)[1] for line in output.splitlines() if 'WRITEBACK_PREVIEW ' in line)
        title, warned, detail = json.loads(preview)
        assert title == 'ZRAM writeback' and warned == (not selection['rescue'])
        assert selection['allowance'] in detail and selection['label'] in detail
        assert 'MEMORY_FINAL tier2' in output, output
        assert 'MEMORY_ZRAM_BUSY ["Busy",false]' in output, output
        assert 'MEMORY_ZRAM_UNKNOWN ["Unavailable",false]' in output, output
        calls = [line.split(' ', 1) for line in (root/'calls').read_text().splitlines()]
        assert all(origin == ('panel' if call.startswith('memory-panel ') else 'legacy' if legacy else 'system') for origin, call in calls), calls
        assert EXPECTED | {'memory-panel ' + ' '.join(selection['request'])} <= {call for origin, call in calls}, calls
        print(f'PASS: {"legacy user" if legacy else "system"} helpers; seven QML models, status, clicks and tier refresh')
