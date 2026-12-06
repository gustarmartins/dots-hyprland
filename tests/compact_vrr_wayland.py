#!/usr/bin/env python3
"""Click the production compact VRR and Awake tiles on two private Wayland outputs.

Run with dbus-run-session -- python tests/compact_vrr_wayland.py. The disposable
home uses fixture VRR and sleep helpers. VRR_TEST_ARTIFACTS keeps screenshots.
"""
import json
import os
from pathlib import Path
import shutil
import socket
import struct
import subprocess
import tempfile
import time

REPO = Path(__file__).resolve().parents[1]
OUT = Path(tempfile.mkdtemp(prefix='qs-compact-vrr-'))
RUN = Path(tempfile.mkdtemp(prefix='qv-'))
ART = Path(os.environ.get('VRR_TEST_ARTIFACTS', OUT))
print('Test output', OUT, flush=True)
env = dict(os.environ)
assert env.get('DBUS_SESSION_BUS_ADDRESS') and f'/run/user/{os.getuid()}/bus' not in env['DBUS_SESSION_BUS_ADDRESS']
for key in ('DISPLAY', 'WAYLAND_DISPLAY', 'WAYLAND_SOCKET', 'XAUTHORITY', 'HYPRLAND_INSTANCE_SIGNATURE', 'XDG_ACTIVATION_TOKEN', 'DESKTOP_STARTUP_ID'):
    env.pop(key, None)
env.update(HOME=str(OUT/'home'), PATH=f'{OUT}/bin:/usr/bin', XDG_CONFIG_HOME=str(OUT/'config'),
           XDG_CACHE_HOME=str(OUT/'cache'), XDG_STATE_HOME=str(OUT/'state'), XDG_DATA_HOME=str(OUT/'data'),
           XDG_RUNTIME_DIR=str(RUN), QT_QPA_PLATFORM='offscreen', AQ_DRM_DEVICES='/nonexistent-test-device',
           DBUS_SYSTEM_BUS_ADDRESS='unix:path=/nonexistent-test-bus', PIPEWIRE_REMOTE='absent-test-socket',
           XDG_CURRENT_DESKTOP='', QT_NO_XDG_DESKTOP_PORTAL='1', NO_AT_BRIDGE='1', QT_QPA_PLATFORMTHEME='')
(OUT/'bin').mkdir()
for name in ('ddcutil', 'brightnessctl', 'curl', 'notify-send', 'geoclue-where-am-i'):
    (OUT/'bin'/name).symlink_to('/usr/bin/false')
subprocess.run(['dbus-update-activation-environment', 'HOME', 'PATH', 'XDG_CONFIG_HOME', 'XDG_CACHE_HOME', 'XDG_STATE_HOME',
                'XDG_DATA_HOME', 'XDG_RUNTIME_DIR', 'DBUS_SYSTEM_BUS_ADDRESS', 'QT_QPA_PLATFORM'], env=env, check=True)
children = []


def start(args, name):
    with (OUT/(name+'.log')).open('w') as log:
        children.append(subprocess.Popen(args, env=env, stdout=log, stderr=subprocess.STDOUT))


def run(*args):
    return subprocess.check_output(args, env=env, text=True, timeout=6, stderr=subprocess.DEVNULL).strip()


def wait_for(label, check, timeout=12):
    end = time.monotonic()+timeout
    while time.monotonic() < end:
        try:
            value = check()
            if value:
                return value
        except (subprocess.SubprocessError, ValueError, KeyError):
            pass
        time.sleep(.06)
    raise AssertionError(f'{label}: {OUT}')


def pointer(output):
    path = RUN/(output+'.sock')
    start(['wayvnc', '--unix-socket', '--socket', str(RUN/(output+'.ctl')), '--output', output, str(path)], 'pointer-'+output)
    wait_for('private pointer', path.is_socket)
    sock = socket.socket(socket.AF_UNIX)
    sock.settimeout(4)
    sock.connect(str(path))
    with sock.makefile('rb') as stream:
        assert stream.read(12).startswith(b'RFB 003.')
        sock.sendall(b'RFB 003.008\n')
        assert 1 in stream.read(stream.read(1)[0])
        sock.sendall(b'\x01')
        assert stream.read(4) == bytes(4)
        sock.sendall(b'\x01')
        stream.read(struct.unpack('!I', stream.read(24)[20:])[0])
    return sock


def ipc(target, *args):
    return run('/usr/bin/qs', '-p', str(entry), 'ipc', 'call', target, *args)


def locate(value):
    return json.loads(ipc('test', 'locate', value))


def capture(name):
    run('grim', '-o', output, str(ART/(output+'-'+name+'.png')))


def click(label, button=1):
    item = wait_for(label, lambda: locate(label))
    surfaces = json.loads(run('hyprctl', '-j', 'layers'))[output]['levels']
    layer = next(w for level in surfaces.values() for w in level if w['namespace'] == 'quickshell:sidebarRight')
    mon = next(m for m in json.loads(run('hyprctl', '-j', 'monitors')) if m['name'] == output)
    x, y = round(layer['x'] - mon['x'] + item['x']), round(layer['y'] - mon['y'] + item['y'])
    sock.sendall(struct.pack('!BBHH', 5, 0, x, y))
    if label in ('controlTile-vrr', 'controlTile-idleInhibitor'): time.sleep(1.1)  # Click with the tooltip already showing.
    for buttons in (button, 0):
        sock.sendall(struct.pack('!BBHH', 5, buttons, x, y))
        time.sleep(.05)


try:
    shell = OUT/'config/quickshell/ii'
    shutil.copytree(REPO/'dots/.config/quickshell/ii', shell)
    directories = shell/'modules/common/Directories.qml'
    directories.write_text(directories.read_text().split('    // Cleanup on init')[0]+'}\n')
    sidebar = shell/'modules/ii/sidebarRight/SidebarRight.qml'
    sidebar.write_text(sidebar.read_text().replace('    id: root', '    id: root\n    property alias testWindow: panelWindow', 1))
    entry = shell/'compact-vrr.qml'
    shutil.copyfile(REPO/'tests/fixtures/compact-vrr.qml', entry)
    settings = OUT/'config/illogical-impulse/config.json'
    settings.parent.mkdir(parents=True)
    settings.write_text(json.dumps({'sidebar':{'keepRightSidebarLoaded':True, 'quickToggles':{'style':'android','android':{'columns':8,
        'toggles':[{'type':'memoryTools','column':0,'row':0,'size':2,'height':1},
                   {'type':'idleInhibitor','column':0,'row':2,'size':1,'height':1},
                   {'type':'vrr','column':7,'row':2,'size':1,'height':1}]}}}}))
    helper = OUT/'home/.local/bin/vrrctl'
    helper.parent.mkdir(parents=True)
    helper.write_text("""#!/usr/bin/python3
import json, sys
from pathlib import Path
p=Path.home()/'fixture-state.json'
state=json.loads(p.read_text())
if sys.argv[1]=='set':
    with (Path.home()/'requests').open('a') as f: print(*sys.argv[2:],file=f)
    if sys.argv[2]=='global': state['globalPolicy']=int(sys.argv[3])
    for m in state['monitors']:
        if m['name']==sys.argv[2]: m['policy']=int(sys.argv[3])
    p.write_text(json.dumps(state))
print(json.dumps(state))
""")
    helper.chmod(0o755)
    sleep_helper = helper.with_name('sleepctl')
    sleep_helper.write_text("""#!/bin/sh
if [ "$1" = set ]; then
    printf '%s\\n' "$*" >> "$HOME/sleep-requests"
fi
printf '%s\\n' '{"keepAwake":true,"hasBattery":true,"onAc":false,"acSleepMinutes":30,"batterySleepMinutes":15}'
""")
    sleep_helper.chmod(0o755)
    memory_status = json.dumps(dict(ok=True, actions=[], preferences=[], operations=[]))
    (shell/'scripts/memory-panel.py').write_text(f"print({memory_status!r})\n")
    start(['kwin_wayland','--virtual','--width','1600','--height','1000','--no-lockscreen','--no-global-shortcuts','--no-kactivities','--socket','parent'], 'kwin')
    wait_for('private parent', lambda: (RUN/'parent').is_socket())
    env.update(WAYLAND_DISPLAY='parent', QT_QPA_PLATFORM='wayland')
    conf = OUT/'hyprland.lua'
    conf.write_text('hl.monitor({output="",mode="1600x1000@60",position="auto",scale=1})\nhl.config({animations={enabled=false},misc={disable_hyprland_logo=true,disable_splash_rendering=true}})\n')
    start(['Hyprland','--config',str(conf)], 'hyprland')
    ctl = wait_for('private IPC', lambda: next((RUN/'hypr').glob('*/.socket.sock'), None))
    env.update(HYPRLAND_INSTANCE_SIGNATURE=ctl.parent.name, WAYLAND_DISPLAY=wait_for('private compositor', lambda: next((p.name for p in RUN.glob('wayland-*') if p.is_socket()), None)))
    wait_for('first output', lambda: json.loads(run('hyprctl','-j','monitors')))
    run('hyprctl','output','create','headless','QS-SECOND')
    mons = wait_for('two outputs', lambda: (m if len(m)==2 else None) if (m:=json.loads(run('hyprctl','-j','monitors'))) else None)
    names = [m['name'] for m in mons]
    (OUT/'home/fixture-state.json').write_text(json.dumps({'globalPolicy':2,'monitors':[
        dict(name=name,label=label,focused=i==0,policy=0,effective=0,gpu=False,width=1600,height=1000,hz=60,mismatch=False)
        for i,(name,label) in enumerate(zip(names, ('Primary test display','Secondary test display')))]}))
    start(['/usr/bin/qs','-p',str(entry)], 'shell')
    writes = OUT/'home/requests'
    expected = []
    for i, output in enumerate(names):
        with pointer(output) as sock:
            wait_for('shell IPC ready',lambda: ipc('test','state'))
            ipc('test','open',output)
            if i == 0:
                click('controlTile-memoryTools')
                wait_for('Memory Tools dialog rendered', lambda: locate('memoryToolsMaster'))
                for down in (1, 0):
                    sock.sendall(struct.pack('!BBxxI', 4, down, 0xff1b))
                    time.sleep(.04)
                wait_for('Memory Tools dismissed', lambda: not locate('memoryToolsMaster'))
            else:
                ipc('test','widenAwakeTile')
                wait_for('Awake tile is two cells wide', lambda: locate('controlTile-idleInhibitor')['width'] > 110)
            click('controlTile-idleInhibitor')
            wait_for('Awake switch rendered', lambda: locate('sleepKeepAwakeSwitch'))
            wait_for('Awake AC timeout rendered', lambda: locate('sleepAcPicker'))
            wait_for('Awake battery timeout rendered', lambda: locate('sleepBatteryPicker'))
            wait_for('Awake watcher', lambda: json.loads(ipc('test','state'))['sleepWatchers'] == 1)
            capture('awake')
            for down in (1, 0):
                sock.sendall(struct.pack('!BBxxI', 4, down, 0xff1b))
                time.sleep(.04)
            wait_for('Awake dismissed and polling stopped', lambda: not locate('sleepPanel')
                     and json.loads(ipc('test','state'))['sleepWatchers'] == 0)
            assert json.loads(ipc('test','state'))['open']
            assert not (OUT/'home/sleep-requests').exists()
            if i == 1:
                click('controlTile-idleInhibitor', button=4)
                requests = OUT/'home/sleep-requests'
                wait_for('Awake right-click toggles once', lambda: requests.exists()
                         and requests.read_text().splitlines() == ['set --keep-awake off'])
            tile = wait_for('compact VRR tile', lambda: locate('controlTile-vrr'))
            assert max(tile['width'], tile['height']) < 110
            click('controlTile-vrr')
            time.sleep(.4)
            capture('clicked')
            assert json.loads(ipc('test','state'))['watchers'] == 1
            for picker in ('vrrMonitorPicker','vrrModePicker'):
                wait_for('rendered '+picker, lambda: locate(picker))
            assert (writes.read_text().splitlines() if writes.exists() else []) == expected
            click('vrrMonitorPicker')
            time.sleep(.3)
            capture('outputs')
            click(('Secondary test display','Primary test display')[i])
            mode = ('1 · Always','2 · Fullscreen only')[i]
            wait_for('chosen display', lambda: locate('vrrMonitorPicker')['text']==('Secondary test display','Primary test display')[i])
            time.sleep(.45)  # Allow the display dropdown to finish closing.
            click('vrrModePicker')
            time.sleep(.3)
            capture('modes')
            click(mode)
            expected.append(f'{names[1-i]} {i+1}')
            wait_for('mode applied only to selected fixture output', lambda: writes.exists() and writes.read_text().splitlines()==expected)
            if i == 0:
                # Escape dismisses the chooser inside the sidebar. Reopen with the tile.
                time.sleep(.45)
                for down in (1, 0):
                    sock.sendall(struct.pack('!BBxxI', 4, down, 0xff1b))
                    time.sleep(.04)
                wait_for('dialog dismissed',lambda: not locate('vrrMonitorPicker'))
                assert json.loads(ipc('test','state'))['open']
                click('controlTile-vrr')
                wait_for('chooser reopens',lambda: locate('vrrModePicker'))
            ipc('sidebarRight','close')
            wait_for('hidden chooser releases watcher',lambda: json.loads(ipc('test','state'))['watchers']==0)
            if i==1:
                ipc('test','expandTile')
                ipc('test','open',output)
                wait_for('expanded tile renders inline selectors',lambda: locate('vrrModePicker'))
                assert locate('controlTile-vrr')['height'] >= 218
                click('vrrMonitorPicker')
                time.sleep(.3)
                click('Global default')
                wait_for('inline global display selected',lambda: locate('vrrMonitorPicker')['text']=='Global default')
                time.sleep(.45)
                click('vrrModePicker')
                time.sleep(.3)
                click('3 · Fullscreen games & video')
                expected.append('global 3')
                wait_for('inline mode applied',lambda: writes.read_text().splitlines()==expected)
                assert json.loads(ipc('test','state'))['watchers']==1
                ipc('sidebarRight','close')
                wait_for('inline panel stops polling',lambda: json.loads(ipc('test','state'))['watchers']==0)
    assert writes.read_text().splitlines()==expected
    print('PASS compact VRR and Awake tiles on both outputs, rendered display and mode lists, scoped writes, Escape, reopen, inline layout and watcher lifecycle', flush=True)
finally:
    for child in reversed(children):
        if child.poll() is None:
            child.terminate()
            try: child.wait(timeout=4)
            except subprocess.TimeoutExpired: child.kill(); child.wait()
