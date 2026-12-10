#!/usr/bin/python3
"""Read installed owners, submit explicit operations and return plain JSON to QML."""
import json
import os
import select
import shutil
import subprocess
import sys
import time
import uuid
from pathlib import Path

import focus_panel

ROOT = Path('/run/focus-mode')
NATIVE = Path('/run/cryod')
ARCH_CLIENT = Path('/usr/bin/cryod-control-client')
LOCAL_CLIENT = Path('/usr/local/libexec/cryod-desktop/cryod-control-client')
UID = os.getuid()


def control(scope, command, **fields):
    client = ARCH_CLIENT if ARCH_CLIENT.is_file() else LOCAL_CLIENT
    if not client.is_file():
        raise ValueError('CryoD control client is unavailable')
    request = dict(version=1, scope=scope, command=command, **fields)
    p = subprocess.run([client, '--timeout-ms', '1500'], input=json.dumps(request)+'\n',
                       text=True, capture_output=True, timeout=3)
    if p.returncode:
        raise ValueError(p.stderr.strip() or 'CryoD control connection unavailable')
    result = json.loads(p.stdout)
    if result.get('ok') is not True or result.get('scope') != scope:
        raise ValueError(result.get('reason', 'Unexpected control response'))
    return result


def window_inventory():
    focus = json.loads(focus_panel.FOCUS.read_text())
    now = time.clock_gettime(time.CLOCK_BOOTTIME) * 1000
    current = (focus['uid'] == UID and focus['fresh'] is True and focus.get('enabled') is not False
               and focus['received_boottime_ms'] <= now < focus['valid_until_boottime_ms'])
    if not current:
        state = 'disabled' if focus.get('enabled') is False else 'stale'
        return dict(windows=[], windowState=state, validForMs=0, windowGeneration=focus.get('daemon_generation'))
    rows = {}
    for w in focus['windows']:
        if w['uid'] != UID or not w['app_id']:
            continue
        # Older feeds identify processes only. Windows sharing one process have
        # one classification target and cannot be pinned by that native version.
        identity = dict(pid=w['pid'], birth=str(w['start_ticks']), slot=w.get('window_slot',0),
                        app=w['app_id'], generation=focus['daemon_generation'], epoch=str(focus['epoch']),
                        first=str(w.get('first_sequence','')))
        if w.get('instance'):
            identity['instance'] = w['instance']
            key = json.dumps([identity[k] for k in ('generation','pid','birth','app','instance')])
        else:
            key = json.dumps(identity, sort_keys=True)
        if key not in rows:
            rows[key] = dict(key=key, window=identity, focused=False, visible=False, count=0, workspace=w['workspace'],
                             workspaceKnown=w.get('workspace_known', True))
        row = rows[key]
        row['focused'] |= w['focused']
        if w.get('visible') is True:
            row['visible'] = True
        elif w.get('visible') is None and row['visible'] is not True:
            row['visible'] = None
        if w['focused']:
            row['workspaceKnown'] = w.get('workspace_known', True)
            row['workspace'] = w['workspace']
        row['count'] += 1
    for row in rows.values():
        w = row['window']
        location = f"workspace {row['workspace']}" if row['workspaceKnown'] else "workspace unavailable"
        if row['count'] > 1:
            location = f"{row['count']} windows"
        row['label'] = f"{w['app']} · {location}"
    labels = [row['label'] for row in rows.values()]
    for row in rows.values():
        if labels.count(row['label']) > 1:
            row['label'] += f" · PID {row['window']['pid']}"
            if not row['window'].get('instance'):
                row['label'] += f" · {row['window']['slot']}"
    ordered = sorted(rows.values(), key=lambda r: (r['window']['app'].casefold(), r['window']['pid'], r['window']['slot']))
    return dict(windows=ordered, windowState='current', validForMs=max(1, int(focus['valid_until_boottime_ms'] - now)),
                windowGeneration=focus['daemon_generation'])


def windows(*, require_fresh=False):
    inventory = window_inventory()
    if require_fresh and inventory['windowState'] != 'current':
        raise ValueError('Waiting for a current window list from CryoD. Refresh in a moment.')
    return inventory['windows']


def target_matches(window, target):
    if not all(str(window.get(key)) == str(target.get(key)) for key in ('pid', 'birth', 'generation', 'app')):
        return False
    if target.get('instance'):
        return window.get('instance') == target['instance']
    return all(key in target and str(window.get(key)) == str(target[key]) for key in ('slot', 'first', 'epoch'))


def process_lifetime(target):
    try:
        proc = Path('/proc') / str(int(target['pid']))
        if proc.stat().st_uid != UID:
            return 'ended'
        fields = (proc/'stat').read_text().rsplit(')', 1)[1].split()
        return 'running' if fields[19] == str(target['birth']) and fields[0] not in ('Z', 'X') else 'ended'
    except (FileNotFoundError, ProcessLookupError):
        return 'ended'
    except (OSError, KeyError, ValueError, IndexError):
        return 'unknown'


def target_state(target, inventory):
    if target is None:
        return 'follow'
    if inventory['windowState'] != 'current':
        return 'waiting-inventory'
    if inventory['windowGeneration'] != target['generation']:
        return 'previous-daemon'
    rows = [row['window'] for row in inventory['windows']]
    if any(target_matches(w, target) for w in rows):
        return 'matched'
    lifetime = process_lifetime(target)
    if lifetime == 'ended':
        return 'ended'
    if lifetime == 'unknown':
        return 'unverified'
    if any(w['pid'] == target['pid'] and w['birth'] == str(target['birth']) for w in rows):
        return 'changed'
    return 'waiting-window'


def check_window(w, *, executable=True):
    def matches(current):
        if w.get('instance'):
            return all(current.get(key) == w[key] for key in ('pid','birth','generation','app','instance'))
        return current == w
    current = [row['window'] for row in windows(require_fresh=True)]
    if not any(matches(row) for row in current):
        if any(all(row.get(k) == w[k] for k in ('pid','birth','app')) for row in current):
            raise ValueError(f"The window list changed. Select {w['app']} from the updated list.")
        if process_lifetime(w) == 'ended':
            raise ValueError(f"The selected run of {w['app']} (PID {w['pid']}) ended. Choose the new run after relaunch.")
        raise ValueError(f"CryoD has no current window for {w['app']} (PID {w['pid']}). Open its window and choose it again.")
    proc = Path('/proc')/str(w['pid'])
    if proc.stat().st_uid != UID or proc.joinpath('stat').read_text().rsplit(')',1)[1].split()[19] != w['birth']:
        raise ValueError('Selected process changed')
    if not executable:
        return
    exe = (proc/'exe').stat()
    return exe.st_dev, exe.st_ino, (proc/'cgroup').read_bytes()


def inspect(w, detailed=True):
    fd = os.pidfd_open(w['pid'])
    try:
        before = check_window(w)
        identity = control('workload-policy', 'inspect', pid=w['pid'])
        observations = {}
        for key, scope, cmd, fields in [
                ('consent','workload-policy','inspect-scopes',dict(pid=w['pid'])),
                ('assessment','heavy-history','assess',dict(pid=w['pid'],start_ticks=w['birth']))]:
            if not detailed:
                break
            try:
                observations[key] = control(scope, cmd, **fields)
            except (OSError, ValueError, subprocess.SubprocessError) as error:
                observations[key] = dict(reason=str(error))
        if check_window(w) != before or select.select([fd], [], [], 0)[0]:
            raise ValueError('Selected app changed during inspection')
        return dict(identity=identity, **observations)
    finally:
        os.close(fd)


def cpu_readback():
    status = json.loads((NATIVE/'status.json').read_text())
    state = status['native']['focus_performance']
    if not state.get('leased') or state.get('uid') != UID or not 0 <= time.time() - status['timestamp'] < 15:
        return {}
    lease = json.loads((NATIVE/'focus-performance-lease.json').read_text())
    if lease.get('scope') != state['scope'] or not lease.get('leased') or lease.get('uid') != UID:
        return {}
    path = Path(state['scope'])
    base = Path(f'/sys/fs/cgroup/user.slice/user-{UID}.slice/user@{UID}.service')
    if not path.is_relative_to(base) or '..' in path.parts:
        return {}
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        stat = os.fstat(fd)
        if (stat.st_dev,stat.st_ino) != (lease['device'], lease['inode']):
            return {}
        group = Path('/proc/self/fd')/str(fd)
        pid = state['pid']
        membership = Path('/proc')/str(pid)/'cgroup'
        expected = '0::/' + str(path.relative_to('/sys/fs/cgroup'))
        if expected not in membership.read_text().splitlines():
            return {}
        values = dict(scope=str(path), pid=pid, generation=state['daemon_generation'], weight=focus_panel.read(group/'cpu.weight'),
                      clamp=focus_panel.read(group/'cpu.uclamp.min'))
        return values if expected in membership.read_text().splitlines() else {}
    except (FileNotFoundError, ProcessLookupError):
        return {}
    finally:
        os.close(fd)


def hardware_panel_available():
    # Run the installed public entry point without elevation. Older paired
    # releases shipped both the panel module and the native target protocol.
    for binary, runtime in (('/usr/bin/focus-mode-apply', '/usr/lib/cryod-desktop'),
                            ('/usr/local/bin/focus-mode-apply', '/usr/local/libexec/cryod-desktop')):
        if not Path(binary).is_file():
            continue
        try:
            probe = subprocess.run([binary, 'capabilities'], capture_output=True, text=True, timeout=2)
            if probe.returncode == 0:
                return json.loads(probe.stdout).get('hardware_panel_version') == 1
            state = json.loads((NATIVE/'status.json').read_text())['native']['focus_performance']
            return (Path(runtime, 'focus_panel.py').is_file() and state.get('window_target_version') == 1)
        except (OSError, ValueError, KeyError, subprocess.SubprocessError):
            return False
    return False


def graphics_readback():
    helper = str(Path.home()/'.local/bin/focus-mode.sh')
    response = subprocess.run([helper, 'panel', json.dumps(dict(action='graphics-profile',args=[]))],
                              text=True, capture_output=True, timeout=10)
    if response.returncode:
        raise ValueError(response.stderr.strip() or 'Graphics owner did not reply')
    data = json.loads(response.stdout)
    if data.get('scope') != 'performance-graphics' or type(data['saved']['hardware']) is not bool:
        raise ValueError('Graphics owner returned an invalid saved preference')
    effects = data['graphics']
    verified = data['observed'].get('hardware') is True
    return dict(requested=data['saved']['hardware'], verified=verified, leased=effects['leased'],
                gpuMode=effects['gpuMode'], latencyOwner=effects['latencyOwner'], latencyActive=effects['latencyActive'])


def cpu_draft(request):
    data_dir = Path(os.environ.get('XDG_DATA_HOME') or Path.home()/'.local/share')
    jar = data_dir/'cryomanager-desktop/cryomanager.jar'
    if not jar.is_file():
        return dict(available=False)
    java = '/usr/lib/jvm/java-17-openjdk/bin/java'
    if not os.access(java, os.X_OK):
        java = shutil.which('java')
    if not java:
        raise ValueError('Java is unavailable for the installed CryoManager CPU editor.')
    entry = 'com.mekki.cryomgr.desktop.app.CpuHardwareCommand'
    args = [java, '-Djava.awt.headless=true', '-XX:+UseSerialGC', '-Xms8m', '-cp', str(jar), entry]
    packet = {k:v for k,v in request.items() if k != 'action'}
    result = subprocess.run(args, input=json.dumps(packet), text=True, capture_output=True,
                            timeout=16 if packet['command'] == 'read' else 55)
    if result.returncode and f'ClassNotFoundException: {entry}' in result.stderr:
        return dict(available=False)
    if not result.stdout.strip():
        raise ValueError(result.stderr.strip() or 'CryoManager returned no CPU draft readback.')
    view = json.loads(result.stdout)
    if result.returncode or view.get('error'):
        raise ValueError(view.get('error') or 'CryoManager could not confirm the CPU draft request.')
    if view.get('version') != 1 or not isinstance(view.get('review'), dict):
        raise ValueError('Unsupported CryoManager CPU draft readback.')
    return dict(view, available=True)


def priority_snapshot():
    result = dict(errors=[], windows=[], windowState='unavailable', validForMs=0, target=None, targetState='unavailable', cpu={})
    try:
        result.update(window_inventory())
    except (OSError, ValueError, KeyError, TypeError) as error:
        result['errors'].append('Could not read the CryoD window list: ' + str(error))
    try:
        try:
            target = json.loads((ROOT/f'target-{UID}.json').read_text())
            if not isinstance(target, dict) or not {'pid','birth','generation','app'}.issubset(target):
                raise ValueError('Incomplete target record')
        except FileNotFoundError:
            target = None
        result['targetState'] = target_state(target, result)
        result['target'] = target
    except (OSError, ValueError, TypeError, KeyError) as error:
        result['errors'].append('Could not read the CPU priority selection: ' + str(error))
    try:
        result['cpu'] = cpu_readback()
    except (OSError, ValueError, KeyError) as error:
        result['errors'].append('Could not verify kernel CPU settings: ' + str(error))
    return result


def snapshot():
    result = priority_snapshot()
    result.update(devices=[], leases=focus_panel.leases(ROOT, UID), hardwarePanel=hardware_panel_available())
    try:
        result['devices'] = [dict(row, governorPath=str(path/'scaling_governor')) if row['kind'] == 'cpu' else row
                             for path, row in focus_panel.hardware()]
    except (OSError, ValueError) as e:
        result['errors'].append('Hardware: ' + str(e))
    try:
        result['graphics'] = graphics_readback()
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as e:
        result['errors'].append('GPU and latency readback: ' + str(e))
    try:
        d = control('heavy-policy', 'snapshot')
        result.update(rules=d['saved']['rules'], revision=d['saved_revision'],
                      adopted=d['adopted'].get('known') and d['adopted'].get('revision') == d['saved_revision'])
    except (OSError, ValueError, subprocess.SubprocessError) as e:
        result['errors'].append(str(e))
    return result


def installed_selector(manifest):
    arch = Path('/usr/bin/cryod-app-launch')
    launcher = arch if arch.is_file() else LOCAL_CLIENT.with_name('cryod-app-launch')
    result = subprocess.run([launcher, '--inspect-installed', '--manifest', json.dumps(manifest)],
                            cwd=manifest['working_directory'] or None, capture_output=True, text=True, timeout=3)
    if result.returncode == 64:
        raise ValueError('The installed launcher needs the desktop-entry inspection update.')
    if result.returncode != 0:
        raise ValueError('The installed entry changed or could not be verified.')
    entry = json.loads(result.stdout)
    return dict(kind='installed-application', uid=entry['uid'], app_id=entry['app_id'],
                definition_sha256=entry['definition_sha256'], manifest_sha256=entry['manifest_sha256'])


def selected_app(a):
    if 'manifest' in a:
        return installed_selector(a['manifest'])
    return inspect(a['window'], detailed=False)['identity'].get('application_selector')


def change_rule(a):
    before = control('heavy-policy', 'snapshot')
    if before['saved_revision'] != a['revision']:
        raise ValueError('Rules changed. Refresh before editing.')
    rules = before['saved']['rules']
    existing = next((r for r in rules if r['id'] == a.get('id')), None)
    if a['action'] == 'remove':
        if not existing:
            raise ValueError('Rule no longer exists')
        change = dict(op='remove', rule_id=existing['id'])
    else:
        if a['category'] not in ('unknown','game','social','other') or a['override'] not in ('inherit','auto','always','never'):
            raise ValueError('Invalid classification')
        if 'window' in a or 'manifest' in a:
            selector = selected_app(a)
            if not selector or selector != a['selector']:
                raise ValueError('App has no matching verified registration')
            existing = next((r for r in rules if r['selector'] == selector), None)
        elif existing:
            selector = existing['selector']
        else:
            raise ValueError('Select a verified app or saved rule')
        rule = dict(existing or dict(id=str(uuid.uuid4()), label=selector['app_id'].encode()[:64].decode(errors='ignore'), selector=selector),
                    category=a['category'], override=a['override'])
        change = dict(op='upsert', rule=rule)
    operation = str(uuid.uuid4())
    prepared = control('heavy-policy', 'prepare', operation_id=operation, origin='quickshell-performance',
                       expected_revision=before['saved_revision'], boot_id=before['boot_id'],
                       expires_boottime_ms=str(int(before['boottime_ms']) + 30000), changes=change)
    if prepared.get('state') != 'prepared':
        raise ValueError(prepared.get('reason','Rule preparation failed'))
    if 'window' in a or 'manifest' in a:
        try:
            if selected_app(a) != a['selector']:
                raise ValueError('Selected app changed')
        except Exception:
            control('heavy-policy','cancel',operation_id=operation)
            raise
    try:
        receipt = control('heavy-policy','commit',operation_id=operation)
    except (ValueError, subprocess.SubprocessError):
        receipt = control('heavy-policy','receipt',operation_id=operation)
    if receipt.get('state') != 'saved':
        raise ValueError('Rule receipt '+operation+' · '+receipt.get('reason','unconfirmed'))
    adopted = receipt.get('adopted', {})
    if adopted.get('known') and adopted.get('revision') == receipt['saved_revision']:
        return 'Rule adopted by CryoD'
    return 'Rule saved · waiting for adoption'


def main(a):
    action = a['action']
    if action == 'snapshot':
        return snapshot()
    if action == 'priority':
        return priority_snapshot()
    if action == 'cpu-draft':
        return cpu_draft(a)
    if action == 'inspect-installed':
        return dict(selector=installed_selector(a['manifest']))
    if action == 'inspect':
        return inspect(a['window'])
    if action in ('rule','remove'):
        return dict(message=change_rule(a))
    if action not in ('pin','pin-app','follow','restore','hardware'):
        raise ValueError('Unknown action')
    if action in ('pin', 'pin-app'):
        check_window(a['window'], executable=False)
    p = subprocess.run([str(Path.home()/'.local/bin/focus-mode.sh'),'panel',json.dumps(a)],
                       text=True, capture_output=True, timeout=8)
    if p.returncode:
        raise ValueError(p.stderr.strip() or 'Request refused')
    return dict(message='' if action in ('pin', 'pin-app', 'follow') else 'Request submitted. Readback follows.')


if __name__ == '__main__':
    try:
        print(json.dumps(main(json.loads(sys.stdin.readline(131072)))))
    except (ValueError, OSError, KeyError, subprocess.SubprocessError) as error:
        print(json.dumps(dict(error=str(error))))
        sys.exit(1)
