#!/usr/bin/env python3
"""Exercise per-output bar settings, edge hover, fullscreen and hotplug on private Wayland outputs."""
import json
import os
from pathlib import Path
import shutil
import socket
import struct
import sys
import subprocess
import tempfile
import time

REPO = Path(__file__).resolve().parents[1]
OUT = Path(tempfile.mkdtemp(prefix='qs-monitor-test-'))
RUNTIME = Path(tempfile.mkdtemp(prefix='qm-'))
RUNTIME.chmod(0o700)
env = os.environ.copy()
assert env.get('DBUS_SESSION_BUS_ADDRESS') and f'/run/user/{os.getuid()}/bus' not in env['DBUS_SESSION_BUS_ADDRESS'], 'Run under dbus-run-session'
for key in ('WAYLAND_DISPLAY', 'WAYLAND_SOCKET', 'DISPLAY', 'HYPRLAND_INSTANCE_SIGNATURE', 'XAUTHORITY'):
    env.pop(key, None)
env.update(HOME=str(OUT/'home'), XDG_CONFIG_HOME=str(OUT/'config'), XDG_DATA_HOME=str(OUT/'data'),
           XDG_CACHE_HOME=str(OUT/'cache'), XDG_STATE_HOME=str(OUT/'state'), XDG_RUNTIME_DIR=str(RUNTIME),
           QT_QPA_PLATFORM='offscreen', AQ_DRM_DEVICES='/nonexistent-test-device', QT_NO_XDG_DESKTOP_PORTAL='1',
           DBUS_SYSTEM_BUS_ADDRESS='unix:path=/nonexistent-test-bus', PIPEWIRE_REMOTE='absent-test-socket',
           QT_QPA_PLATFORMTHEME='', XDG_CURRENT_DESKTOP='', NO_AT_BRIDGE='1')
(OUT/'home').mkdir()
fakebin = OUT / 'bin'
fakebin.mkdir()
for name in ('geoclue-where-am-i', 'curl', 'notify-send'):
    (fakebin/name).symlink_to('/usr/bin/false')
# Simulate one working DDC output and one display without a backlight.
(fakebin/'ddcutil').write_text("""#!/bin/sh
case "$1" in
  detect) test ! -f "$HOME/no-ddc" || exit 0
          printf 'Display 1\n I2C bus: /dev/i2c-9\n DRM connector: card1-QS-SECOND\n\n' ;;
  -b) case "$3" in
        getvcp) echo 'VCP 10 C 25 100' ;;
        setvcp) echo "$*" >> "$HOME/brightness-writes" ;;
      esac ;;
esac
""")
(fakebin/'brightnessctl').write_text("""#!/bin/sh
if [ "$5" = s ]; then echo "$*" >> "$HOME/brightness-writes"; fi
""")
for name in ('ddcutil','brightnessctl'):
    (fakebin/name).chmod(0o755)
env['PATH'] = f'{fakebin}:/usr/bin'
subprocess.run(['dbus-update-activation-environment', 'HOME', 'XDG_CONFIG_HOME', 'XDG_DATA_HOME',
                'XDG_CACHE_HOME', 'XDG_STATE_HOME', 'XDG_RUNTIME_DIR', 'QT_QPA_PLATFORM',
                'DBUS_SYSTEM_BUS_ADDRESS', 'PATH'], env=env, check=True)
processes = []


def launch(command, name):
    with (OUT/(name+'.log')).open('w') as log:
        process = subprocess.Popen(command, env=env, stdout=log, stderr=subprocess.STDOUT)
    processes.append(process)
    return process


def until(description, check):
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        try:
            result = check()
            if result:
                return result
        except (subprocess.SubprocessError, json.JSONDecodeError):
            pass
        time.sleep(.08)
    if (OUT/'shell.log').exists() and 'entry' in globals():
        print('workspaces', run('hyprctl','-j','workspaces'), flush=True)
        if 'slots' in globals():
            print('slots', {m['name']:list(slots(m['name'])) for m in monitors()}, flush=True)
        print('state', ipc('test', 'state'), 'cursor', run('hyprctl', '-j', 'cursorpos'), 'layers', layers(), 'monitors',
              [(m['name'], m['x'], m['y'], m['reserved']) for m in monitors()], flush=True)
    raise AssertionError(f'{description}: see {OUT}')


def run(*args):
    result = subprocess.run(args, env=env, text=True, timeout=5, capture_output=True)
    if result.returncode:
        with (OUT/'commands.log').open('a') as log:
            print(args, result.returncode, result.stderr, result.stdout, file=log)
        result.check_returncode()
    return result.stdout.strip()


def monitors():
    return json.loads(run('hyprctl', '-j', 'monitors'))


def layers():
    return {name: [layer for level in monitor['levels'].values() for layer in level]
            for name, monitor in json.loads(run('hyprctl', '-j', 'layers')).items()}


def has_layout(expected):
    by_monitor = {m['name']: m for m in monitors()}
    found = {}
    for name, surfaces in layers().items():
        for surface in surfaces:
            if surface['namespace'] not in ('quickshell:bar', 'quickshell:verticalBar'):
                continue
            if name in found:
                return False
            m = by_monitor[name]
            if surface['namespace'] == 'quickshell:bar':
                found[name] = 'top' if abs(surface['y'] - m['y']) <= 1 else 'bottom'
                if abs(surface['w'] - m['width']) > 2:
                    return False
                if found[name] == 'bottom' and abs(surface['y'] + surface['h'] - m['y'] - m['height']) > 1:
                    return False
            else:
                found[name] = 'left' if abs(surface['x'] - m['x']) <= 1 else 'right'
                if abs(surface['h'] - m['height']) > 2:
                    return False
                if found[name] == 'right' and abs(surface['x'] + surface['w'] - m['x'] - m['width']) > 1:
                    return False
    return found == expected


def layout(expected):
    until(f'bar surfaces {expected}', lambda: has_layout(expected))


def ipc(target, *args):
    return run('/usr/bin/qs', '-p', str(entry), 'ipc', 'call', target, *args)


def choose(output, field, value):
    response = ipc('test', 'choose', output, field, value)
    assert response == 'true', (output, field, value, response, ipc('test', 'state'))


def bars():
    return {bar['output']: bar for bar in json.loads(ipc('test', 'state'))['bars']}


def connect_pointer(output, suffix=''):
    # Nested KWin has no physical pointer. RFB input is confined to this
    # compositor and its private Unix socket, including when testing edge pixels.
    path = RUNTIME/f'pointer-{output}{suffix}.sock'
    launch(['wayvnc', '--unix-socket', '--socket', str(RUNTIME/f'control-{output}{suffix}'), '--output', output, str(path)], 'pointer-'+output)
    until('private pointer server', path.is_socket)
    conn = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    conn.settimeout(5)
    conn.connect(str(path))
    reader = conn.makefile('rb')
    assert reader.read(12).startswith(b'RFB 003.')
    conn.sendall(b'RFB 003.008\n')
    methods = reader.read(reader.read(1)[0])
    assert 1 in methods, methods
    conn.sendall(b'\x01')
    assert reader.read(4) == bytes(4)
    conn.sendall(b'\x01')
    header = reader.read(24)
    reader.read(struct.unpack('!I', header[20:])[0])
    reader.close()
    return conn


def move(x, y):
    pointer.sendall(struct.pack('!BBHH', 5, 0, x, y))


try:
    shell = OUT/'config/quickshell/ii'
    shutil.copytree(REPO/'dots/.config/quickshell/ii', shell)
    # Give the real resolver a disposable kernel backlight tree.
    backlights = OUT / 'sys/class/backlight'
    backlights.mkdir(parents=True)
    resolver = shell / 'scripts/backlight-info.py'
    resolver.write_text(resolver.read_text().replace('/sys/class/backlight', str(backlights)))
    directory = shell/'modules/common/Directories.qml'
    directory.write_text(directory.read_text().split('    // Cleanup on init')[0] + '}\n')
    resources = shell/'modules/ii/bar/Resources.qml'
    resources.write_text(resources.read_text().replace('    id: root', '    id: root\n    objectName: "test-resources"', 1))
    tray_item = shell/'modules/ii/bar/SysTrayItem.qml'
    tray_item.write_text(tray_item.read_text().replace('    id: root', '    id: root\n    objectName: "test-tray-item"\n    property alias testMenu: menu.item', 1))
    widget = shell/'modules/ii/bar/Workspaces.qml'
    widget.write_text(widget.read_text().replace('    id: root', '    id: root\n    objectName: "test-workspaces"\n    property alias testModel: wsModel', 1))
    entry = shell/'bar-monitors.qml'
    fixture = 'dock-monitors.qml' if '--dock' in sys.argv else 'bar-monitors.qml'
    shutil.copyfile(REPO/'tests/fixtures'/fixture, entry)
    if '--dock' in sys.argv:
        # The desktop daemon and the real focus receipt are outside this fixture.
        session_file = shell/'services/CryoDSession.qml'
        session_file.write_text(session_file.read_text().replace('"/run/cryod"', json.dumps(str(OUT/'fixture-cryod'))))
        (OUT/'fixture-cryod').mkdir()
        (OUT/'fixture-cryod/focus.json').write_text('{}')
        helper = OUT/'home/.local/bin/cryod-dock-usage'
        helper.parent.mkdir(parents=True)
        helper.write_text("""#!/usr/bin/python3
import json,os,sys
from pathlib import Path
home=Path.home()
if sys.argv[1]=='rank':
 print(json.dumps({'version':1,'days':7,'apps':[{'id':'footclient','focusedMs':60000}]}))
else:
 (home/'collector.pid').write_text(str(os.getpid()))
 for request in sys.stdin:
  with (home/'collector.samples').open('a') as log: log.write(request)
""")
        if os.environ.get('QS_TEST_DOCK_USAGE'):
            # Exercise the companion project on synthetic receipts. Its only
            # input substitution is the private daemon publication path.
            provider = OUT/'usage-provider'
            shutil.copy2(os.environ['QS_TEST_DOCK_USAGE'], provider)
            helper.write_text(f"""#!/usr/bin/python3
import os,runpy,sys
from pathlib import Path
provider = runpy.run_path({str(provider)!r})['main']
provider.__globals__['FOCUS'] = Path({str(OUT/'fixture-cryod/focus.json')!r})
if sys.argv[1] == 'collect':
 (Path.home()/'collector.pid').write_text(str(os.getpid()))
 stream = sys.stdin
 def observed():
  for line in stream:
   yield line
   with (Path.home()/'collector.samples').open('a') as log: log.write(line)
 sys.stdin = observed()
provider()
""")
        helper.chmod(0o755)
        fx = OUT/'home/.local/state/desktop-effects/state.json'
        fx.parent.mkdir(parents=True)
        fx.write_text('{"preset":"balanced","blur":true,"tempo":85}')
    settings = OUT/'config/illogical-impulse/config.json'
    settings.parent.mkdir(parents=True)
    second = 'QS-SECOND'
    settings.write_text(json.dumps({'bar': {'screenList': [second], 'cornerStyle': 1, 'autoHide': {'pushWindows': True},
                                             'weather': {'enable': False}}, 'preserve': 123}))
    launch(['kwin_wayland', '--virtual', '--width', '1280', '--height', '720', '--no-lockscreen',
            '--no-global-shortcuts', '--no-kactivities', '--socket', 'test-parent'], 'kwin')
    until('private KWin', lambda: (RUNTIME/'test-parent').is_socket())
    env.update(WAYLAND_DISPLAY='test-parent', QT_QPA_PLATFORM='wayland')
    config = OUT/'hyprland.lua'
    config.write_text('hl.monitor({output="",mode="1280x720@60",position="auto",scale=1})\n'
                      'hl.config({animations={enabled=false},misc={disable_hyprland_logo=true},input={follow_mouse=0}})\n')
    launch(['Hyprland', '--config', str(config)], 'hyprland')
    ipc_socket = until('private Hyprland', lambda: next((RUNTIME/'hypr').glob('*/.socket.sock'), None))
    env['HYPRLAND_INSTANCE_SIGNATURE'] = ipc_socket.parent.name
    env['WAYLAND_DISPLAY'] = until('private Wayland', lambda: next((p.name for p in RUNTIME.glob('wayland-*') if p.is_socket()), None))
    parent_output = until('parent output', monitors)[0]['name']
    first = 'eDP-1'
    run('hyprctl', 'output', 'create', 'headless', first)
    assignments = {first: [1, 2, 4, 5, 11], second: [6, 7, 9, 10, 16]}
    with config.open('a') as rules:
        rules.write(f'hl.monitor({{output="{parent_output}",disabled=true}})\n')
        for name, ids in assignments.items():
            for ws in ids:
                rules.write(f'hl.workspace_rule({{workspace="{ws}",monitor="{name}"}})\n')
    run('hyprctl', 'reload')
    run('hyprctl', 'output', 'create', 'headless', second)
    until('second output', lambda: len(monitors()) == 2)
    for workspace in (6, 1):
        run('hyprctl', 'dispatch', f'hl.dsp.focus({{workspace={workspace}}})')
    launch(['/usr/bin/qs', '-p', str(entry)], 'shell')
    layout({second: 'top'})
    if '--dock' in sys.argv:
        from dock_monitor_cases import exercise
        exercise(first, second, ipc, run, launch, until, layers, monitors, connect_pointer, settings, OUT)
        sys.exit(0)
    assert not json.loads(ipc('test', 'state'))['editorVisible']
    ipc('test', 'setEnabled', 'true')
    until('settings ready', lambda: json.loads(ipc('test', 'state'))['editorVisible'])
    choose(first, 'edge', 'bottom')
    choose(first, 'visibility', 'hover')
    choose(second, 'edge', 'right')
    choose(second, 'visibility', 'always')
    def brightness():
        return {v['name']:v for v in json.loads(ipc('test','brightness'))}
    until('fake DDC readback',lambda: brightness().get(second,{}).get('ready'))
    assert brightness()[second]['value']==.25 and brightness()[second]['ddc']
    assert brightness()[first]['value']==0 and not brightness()[first]['ready']
    writes = OUT/'home/brightness-writes'
    time.sleep(.36)
    assert not writes.exists(), 'Startup wrote brightness before user input'
    ipc('test','setBrightness',first,'0.8')
    ipc('test','setBrightness',second,'0.4')
    until('one targeted DDC write',lambda: writes.exists() and writes.read_text().splitlines()==['-b 9 setvcp 10 40'])
    # The settings editor flushes synchronously even if another setting is being saved.
    for edge in ('left', 'right'):
        assert ipc('test', 'editDuringSave', second, edge) == 'true'
        saved = json.loads(settings.read_text())
        assert saved['preserve'] == 123
        assert next(row for row in saved['bar']['monitorOverrides'] if row['output'] == second)['edge'] == edge
    tray_client = OUT/'tray.py'
    tray_client.write_text('''from PySide6.QtGui import QIcon, QPixmap
from PySide6.QtWidgets import QApplication, QMenu, QSystemTrayIcon
app = QApplication([])
app.setApplicationName("bar-tray-fixture")
app.setQuitOnLastWindowClosed(False)
pixmap = QPixmap(20,20)
pixmap.fill("blue")
tray = QSystemTrayIcon(QIcon(pixmap))
menu = QMenu()
menu.addAction("Fixture entry")
tray.setContextMenu(menu)
tray.show()
app.exec()
''')
    launch(['/usr/bin/python', str(tray_client)], 'tray')
    both = {first: 'bottom', second: 'right'}
    layout(both)
    m = next(m for m in monitors() if m['name'] == first)
    pointer = connect_pointer(first)
    x, y = 80, m['height'] - 1
    move(x, y - 200)
    until('hidden bottom bar and reserved right edge', lambda: bars()[first]['zone'] == 0 and bars()[second]['zone'] > 0)
    move(x, y)
    until('hover reveals bottom bar', lambda: bars()[first]['revealed'] and bars()[first]['zone'] > 0)
    # Warm the production resource popup before verifying fullscreen tears it down.
    pos = until('resource target inside the revealed bar', lambda: json.loads(ipc('test', 'resourcePoint', first)))
    move(pos['x'], pos['y'])
    until('resource overlay on hovered output', lambda: any(l['namespace'] == 'quickshell:popup' for l in layers()[first]))
    move(x, y - 200)
    until('leaving hides bottom bar', lambda: not bars()[first]['revealed'] and bars()[first]['zone'] == 0)
    ipc('test', 'pushWindows', 'false')
    move(x, y)
    until('hover reveal without moving windows', lambda: bars()[first]['revealed'] and bars()[first]['zone'] == 0)
    move(x, y - 200)
    until('bar retracts without moving windows', lambda: not bars()[first]['revealed'])
    ipc('test', 'toggleMedia', second)
    until('media controls open on their bar output', lambda: any(l['namespace'] == 'quickshell:mediaControls' for l in layers()[second]))
    ipc('test', 'toggleMedia', second)
    ipc('test', 'localWorkspaces', 'true')
    second_pointer = connect_pointer(second)

    # A shared OSD follows keyboard focus and reads the destination bar edge.
    choose(first, 'edge', 'top')
    choose(first, 'visibility', 'always')
    layout({first: 'top', second: 'right'})
    def overlay(name, namespace):
        return next((layer for layer in layers().get(name, []) if layer['namespace']==namespace), None)

    for name in (first, second):
        run('hyprctl','dispatch',f'hl.dsp.focus({{monitor="{name}"}})')
        ipc('test','osd','true')
        osd=until('OSD on '+name, lambda: overlay(name,'quickshell:onScreenDisplay'))
        monitor=next(m for m in monitors() if m['name']==name)
        assert (osd['y']-monitor['y'] < monitor['height']/2) == (name==first), (name,osd)
    ipc('test','osd','false')
    until('OSD unmapped',lambda: not any(overlay(n,'quickshell:onScreenDisplay') for n in (first,second)))

    run('hyprctl','dispatch',f'hl.dsp.focus({{monitor="{first}"}})')
    ipc('wallpaperSelector','toggle')
    until('wallpaper selector mapped',lambda: any(overlay(n,'quickshell:wallpaperSelector') for n in (first,second)))
    ipc('wallpaperSelector','toggle')
    until('wallpaper selector closed',lambda: not any(overlay(n,'quickshell:wallpaperSelector') for n in (first,second)))

    for name, conn, edge in [(first,pointer,'top'),(second,second_pointer,'right')]:
        def read_tray():
            return json.loads(ipc('test','tray',name))
        target=until('fixture tray icon on '+name, read_tray)
        for mask in (0,4,0):
            conn.sendall(struct.pack('!BBHH',5,mask,target['x'],target['y']))
            time.sleep(.05)
        until('tray menu on '+name,lambda: (item:=read_tray()) and item['shown'] and item['host']==name and item['edge']==edge)
        time.sleep(.2)
        run('grim','-o',name,str(OUT/('tray-'+edge+'.png')))
        for mask in (0,1,0):
            conn.sendall(struct.pack('!BBHH',5,mask,100,300))
            time.sleep(.05)
        until('tray menu dismissed',lambda: not read_tray()['shown'])
    for name, conn, edge in [(first,pointer,'top'),(second,second_pointer,'right'),(second,second_pointer,'left')]:
        choose(name,'edge',edge)
        choose(name,'visibility','hover')
        mon=next(m for m in monitors() if m['name']==name)
        point = {'top': (200, 0), 'left': (0, 200), 'right': (mon['width'] - 1, 200)}[edge]
        for (px, py), shown in [((200, 200), False), (point, True), ((200, 200), False)]:
            conn.sendall(struct.pack('!BBHH',5,0,px,py))
            until(edge+' hover state '+str(shown),lambda: bars()[name]['revealed']==shown)
    choose(second,'edge','right')
    choose(second,'visibility','always')
    choose(first, 'edge', 'bottom')
    choose(first, 'visibility', 'hover')
    layout(both)
    run('hyprctl','dispatch',f'hl.dsp.focus({{monitor="{first}"}})')

    def slots(output):
        return {pos['id']: (pos['x'], pos['y']) for pos in json.loads(ipc('test', 'workspaceSlots', output))}

    def active_pair():
        return {m['name']: m['activeWorkspace']['id'] for m in monitors()}

    def navigate(conn, output, slot, button, expected):
        sx, sy = slots(output)[slot]
        # Wait for the layout and pointer enter after a model or output change.
        def point_at_slot():
            nonlocal sx, sy
            sx, sy = slots(output)[slot]
            conn.sendall(struct.pack('!BBHH', 5, 0, sx, sy))
            return int(ipc('test', 'hoveredSlot', output)) == slot
        until('pointer over workspace '+str(slot), point_at_slot)
        for mask in (button, 0):
            conn.sendall(struct.pack('!BBHH', 5, mask, sx, sy))
        until(f'{output} button {button} stays local: {expected}', lambda: active_pair() == expected)

    for name, ids in assignments.items():
        until('only local slots on '+name, lambda: list(slots(name)) == ids)
    # Click empty slots, scroll across gaps, and wrap at both ends.
    navigate(second_pointer, second, 7, 1, {first: 1, second: 7})
    navigate(second_pointer, second, 7, 16, {first: 1, second: 9})
    navigate(second_pointer, second, 16, 1, {first: 1, second: 16})
    navigate(second_pointer, second, 16, 16, {first: 1, second: 6})
    navigate(second_pointer, second, 6, 8, {first: 1, second: 16})
    move(x, y)
    until('horizontal strip revealed', lambda: bars()[first]['revealed'])
    navigate(pointer, first, 4, 1, {first: 4, second: 16})
    navigate(pointer, first, 4, 8, {first: 2, second: 16})
    # Keep a real window on the workspace so Hyprland retains it across moves.
    run('hyprctl', 'dispatch', 'hl.dsp.focus({workspace=16})')
    launch(['foot', '--app-id=resident', '/usr/bin/sleep', '240'], 'resident')
    until('resident window on 16', lambda: any(w['class'] == 'resident' and w['workspace']['id'] == 16
          for w in json.loads(run('hyprctl', '-j', 'clients'))))
    # Keep mapped workspaces on the output where Hyprland actually put them.
    run('hyprctl', 'dispatch', f'hl.dsp.workspace.move({{workspace=16,monitor="{first}"}})')
    until('moved workspace changes strips', lambda: 16 in slots(first) and 16 not in slots(second))
    run('hyprctl', 'dispatch', f'hl.dsp.workspace.move({{workspace=16,monitor="{second}"}})')
    until('workspace restored to second strip', lambda: 16 in slots(second) and 16 not in slots(first))
    # Reassign an empty slot through normal config reload, without restarting QS.
    config.write_text(config.read_text().replace(f'workspace="11",monitor="{first}"', f'workspace="11",monitor="{second}"'))
    run('hyprctl', 'reload')
    until('empty workspace follows rule reload', lambda: 11 in slots(second) and 11 not in slots(first))
    ipc('test', 'localWorkspaces', 'false')
    until('global workspace groups restored', lambda: list(slots(first)) == list(range(1, 11)))
    ipc('test', 'localWorkspaces', 'true')
    second_pointer.close()
    choose(second, 'edge', 'hidden')
    layout({first: 'bottom'})
    choose(second, 'edge', 'right')
    choose(first, 'edge', 'left')
    layout({first: 'left', second: 'right'})
    choose(first, 'edge', 'bottom')
    ipc('bar', 'toggle')
    layout({})
    ipc('bar', 'toggle')
    layout(both)
    ipc('test', 'lock', 'true')
    layout({})
    ipc('test', 'lock', 'false')
    layout(both)
    run('hyprctl', 'dispatch', f'hl.dsp.focus({{monitor="{first}"}})')
    launch(['foot', '--app-id=bar-test', '/usr/bin/sleep', '120'], 'client')
    until('private window', lambda: json.loads(run('hyprctl', '-j', 'activewindow')).get('class') == 'bar-test')
    move(x, y)
    until('bar revealed before fullscreen', lambda: bars()[first]['revealed'])
    pos = until('resource target before fullscreen', lambda: json.loads(ipc('test', 'resourcePoint', first)))
    move(pos['x'], pos['y'])
    until('mapped popup before fullscreen', lambda: any(l['namespace'] == 'quickshell:popup' for l in layers()[first]))
    run('hyprctl', 'dispatch', 'hl.dsp.window.fullscreen({mode="fullscreen",action="set"})')
    layout({second: 'right'})
    until('fullscreen output free of QS layers', lambda: not any(l['namespace'].startswith('quickshell:') for l in layers()[first]))
    client_address = int(json.loads(run('hyprctl', '-j', 'activewindow'))['address'], 16)
    def solitary(output):
        monitor = next(m for m in monitors() if m['name'] == output)
        return int(monitor['solitary'], 16) == client_address
    until('fullscreen client is solitary on hover output', lambda: solitary(first))
    ipc('test', 'superDown', 'true')
    layout(both)
    ipc('test', 'superDown', 'false')
    layout({second: 'right'})
    run('hyprctl', 'dispatch', 'hl.dsp.window.fullscreen({mode="fullscreen",action="unset"})')
    layout(both)
    run('hyprctl', 'dispatch', f'hl.dsp.window.move({{monitor="{second}",window="class:bar-test",follow=true}})')
    until('client on second output', lambda: json.loads(run('hyprctl', '-j', 'activewindow')).get('monitor')
          == next(m['id'] for m in monitors() if m['name'] == second))
    run('hyprctl', 'dispatch', 'hl.dsp.window.fullscreen({mode="fullscreen",action="set"})')
    layout({first: 'bottom'})
    until('fullscreen client is solitary on fixed output', lambda: solitary(second))
    until('always-visible bar clears fullscreen', lambda: not any(l['namespace'].startswith('quickshell:') for l in layers()[second]))
    run('hyprctl', 'dispatch', 'hl.dsp.window.fullscreen({mode="fullscreen",action="unset"})')
    layout(both)
    run('hyprctl', 'output', 'remove', second)
    layout({first: 'bottom'})
    until('secondary unplug migrates its occupied workspace', lambda: 16 in slots(first))
    until('unplug retires DDC controller', lambda: set(brightness())=={first})
    # Edit the disconnected output's saved row without changing the remaining bar.
    choose(second, 'edge', 'left')
    layout({first:'bottom'})
    run('hyprctl', 'output', 'create', 'headless', second)
    layout({first:'bottom',second:'left'})
    choose(second, 'edge', 'right')
    layout(both)
    def matches_real_owners():
        workspaces = json.loads(run('hyprctl', '-j', 'workspaces'))
        displayed = {m['name']: set(slots(m['name'])) for m in monitors()}
        return all(ws['id'] in displayed.get(ws['monitor'], set()) and
                   all(ws['id'] not in ids for name, ids in displayed.items() if name != ws['monitor'])
                   for ws in workspaces if ws.get('id', 0) > 0)
    until('both bars honor owners after secondary reconnect', matches_real_owners)
    pointer.close()
    run('hyprctl', 'output', 'remove', first)
    until('primary disconnected', lambda: [m['name'] for m in monitors()] == [second])
    layout({second: 'right'})
    until('primary unplug migrates its occupied workspaces', matches_real_owners)
    run('hyprctl', 'output', 'create', 'headless', first)
    layout(both)
    until('both bars honor owners after primary reconnect', matches_real_owners)

    # Without explicit rules, two outputs show only their live workspaces.
    config.write_text('\n'.join(line for line in config.read_text().splitlines() if 'hl.workspace_rule' not in line) + '\n')
    run('hyprctl', 'reload')
    def only_live():
        ws = json.loads(run('hyprctl', '-j', 'workspaces'))
        return all(set(slots(m['name'])) == {w['id'] for w in ws if w.get('id',0)>0 and w['monitor']==m['name']}
                   for m in monitors())
    until('unassigned multi-monitor strips', only_live)
    run('hyprctl', 'output', 'remove', second)
    layout({first:'bottom'})
    run('hyprctl', 'dispatch', 'hl.dsp.focus({workspace=1})')
    pointer = connect_pointer(first, '-reconnected')
    until('undocked laptop offers empty slots', lambda: list(slots(first)) == list(range(1, 11)))
    move(x,y)
    until('undocked laptop hover', lambda: bars()[first]['revealed'])
    navigate(pointer, first, 8, 1, {first:8})
    # Simulate a now-readable laptop backlight when docking again.
    panel = backlights / 'fixture-panel'
    panel.mkdir()
    (panel / 'brightness').write_text('37')
    (panel / 'max_brightness').write_text('100')
    run('hyprctl', 'output', 'create', 'headless', second)
    layout(both)
    until('docked laptop restores local strips', only_live)
    ipc('test', 'setEnabled', 'false')
    layout({second: 'top'})
    ipc('test', 'setEnabled', 'true')
    layout(both)
    until('reconnected DDC output reads its current value',lambda: brightness().get(second,{}).get('value')==.25)
    time.sleep(.36)
    assert writes.read_text().splitlines()==['-b 9 setvcp 10 40'], 'Unplug or reconnect rewrote brightness'
    until('laptop backlight readback', lambda: brightness()[first]['ready'] and brightness()[first]['value']==.37)
    ipc('test','setBrightness',first,'0.73')
    until('laptop backlight reaches requested percent',
          lambda: writes.read_text().splitlines()[-1] == '--class backlight --device fixture-panel s 73% --quiet')
    assert writes.read_text().count('setvcp')==1, 'Laptop adjustment changed the external monitor'
    # A connected external display without DDC must never inherit the laptop backlight.
    (OUT/'home/no-ddc').touch()
    run('hyprctl', 'output', 'remove', second)
    layout({first:'bottom'})
    run('hyprctl', 'output', 'create', 'headless', second)
    layout(both)
    until('external output has no brightness control', lambda: second in brightness() and not brightness()[second]['ddc'])
    time.sleep(.35)
    assert brightness()[first]['ready'] and not brightness()[second]['ready'], brightness()
    previous = writes.read_text()
    ipc('test','setBrightness',second,'0.66')
    time.sleep(.35)
    assert writes.read_text() == previous, 'External slider wrote laptop backlight'

    # Kernel backlights attached to an external DRM connector remain controllable.
    external = OUT / 'sys/devices/drm' / ('card1-' + second) / 'backlight/fixture-external'
    external.mkdir(parents=True)
    (external / 'brightness').write_text('51')
    (external / 'max_brightness').write_text('100')
    (backlights / external.name).symlink_to(external, target_is_directory=True)
    run('hyprctl', 'output', 'remove', second)
    layout({first:'bottom'})
    run('hyprctl', 'output', 'create', 'headless', second)
    layout(both)
    until('external connector-specific backlight', lambda: brightness().get(second,{}).get('value') == .51)
    ipc('test','setBrightness',second,'0.66')
    until('external backlight accepts its own slider', lambda: writes.read_text().splitlines()[-1]
          == '--class backlight --device fixture-external s 66% --quiet')
    assert all('fixture-external' in cmd for cmd in writes.read_text()[len(previous):].splitlines())
    saved = json.loads(settings.read_text())
    assert saved['preserve'] == 123 and saved['bar']['screenList'] == [second]
    assert sorted(saved['bar']['monitorOverrides'], key=lambda r: r['output']) == sorted([
        dict(output=first, edge='bottom', visibility='hover'),
        dict(output=second, edge='right', visibility='always')], key=lambda r: r['output'])
    log = (OUT/'shell.log').read_text()
    assert not any(any(name in line for name in ('/Workspaces.qml', '/Bar.qml', '/VerticalBar.qml', '/MaterialSymbol.qml', '/Brightness.qml'))
                   and ('Unable to assign' in line or 'TypeError' in line or 'ReferenceError' in line)
                   for line in log.splitlines())
    print(f'PASS four bar edges and hover zones, DDC read/write isolation, OSD and media placement, '
          f'wallpaper selection, tray menus, monitor-local clicks and wheel wrap, workspace moves, reload, '
          f'settings persistence, bar toggle, lock, solitary fullscreen, Super peek and hotplug ({OUT})')
finally:
    for process in reversed(processes):
        if process.poll() is not None and process.returncode:
            print('Child exited', process.args[0], process.returncode, flush=True)
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=4)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait()
