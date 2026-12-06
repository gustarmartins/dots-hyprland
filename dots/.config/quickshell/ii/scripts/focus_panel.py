"""Hardware discovery and the installer-owned focus-mode-apply panel extension."""
from contextlib import contextmanager
import json
import os
import re
import tempfile
import time
from pathlib import Path

CPU = Path('/sys/devices/system/cpu/cpufreq')
DRM = Path('/sys/class/drm')
FOCUS = Path('/run/cryod/focus.json')


def read(path):
    return path.read_text().strip()


def save(path, data):
    with tempfile.NamedTemporaryFile(mode='w', dir=path.parent, delete=False) as out:
        try:
            json.dump(data, out)
            out.flush()
            os.fsync(out.fileno())
            os.fchmod(out.fileno(), 0o644)
            os.replace(out.name, path)
        finally:
            Path(out.name).unlink(missing_ok=True)


def hardware():
    rows = []
    if (CPU/'boost').is_file():
        rows.append((CPU, dict(kind='boost', label='CPU boost · whole system', current=read(CPU/'boost'),
                               choices=['0','1'], names={'0':'Off','1':'Allow boost'})))
    for path in sorted(CPU.glob('policy[0-9]*'), key=lambda p: int(p.name[6:])):
        row = dict(kind='cpu', label='CPU policy ' + path.name[6:], cpus=read(path/'related_cpus'),
                   domain=read(path/'freqdomain_cpus') if (path/'freqdomain_cpus').exists() else read(path/'related_cpus'),
                   frequencies=read(path/'scaling_available_frequencies').split() if (path/'scaling_available_frequencies').exists() else [],
                   driver=read(path/'scaling_driver'), current=read(path/'scaling_governor'),
                   choices=[g for g in read(path/'scaling_available_governors').split() if g != 'userspace'],
                   minimum=read(path/'scaling_min_freq'), maximum=read(path/'scaling_max_freq'),
                   epp=(path/'energy_performance_preference').exists())
        rows.append((path, row))
    for card in sorted(DRM.glob('card[0-9]*')):
        path = (card/'device').resolve()
        if not (path/'pp_power_profile_mode').is_file() or read(path/'vendor') != '0x1002':
            continue
        profiles = re.findall(r'^\s*(\d+)\s+([\w_]+)\s*(\*?)\s*:', read(path/'pp_power_profile_mode'), re.M)
        current = next((i for i, _, mark in profiles if mark), '')
        rows.append((path, dict(kind='gpu', label='AMD GPU ' + path.name, current=current,
                                dpm=read(path/'power_dpm_force_performance_level'),
                                choices=[i for i, name, _ in profiles if name != 'CUSTOM'],
                                names={i: name for i, name, _ in profiles})))
    for path, row in rows:
        st = path.stat()
        row['id'] = f'{row["kind"]}:{path.name}:{st.st_dev}:{st.st_ino}'
    return rows


def journal(root, uid):
    return root/f'panel-hardware-{uid}.json'


def leases(root, uid):
    path = journal(root, uid)
    return json.loads(read(path)) if path.exists() else {}


def gpu_leased(root, uid):
    return any(key.startswith('gpu:') for key in leases(root, uid))


def write(path, value, getter=None):
    path.write_text(value + '\n')
    actual = getter() if getter else read(path)
    if actual != value:
        raise ValueError('Driver did not confirm ' + value)


def profile_value(path):
    match = re.search(r'^\s*(\d+)\s+[\w_]+\s*\*\s*:', read(path/'pp_power_profile_mode'), re.M)
    return match[1] if match else ''


@contextmanager
def device_path(path, key):
    fd = os.open(path, os.O_DIRECTORY | os.O_RDONLY | os.O_NOFOLLOW)
    try:
        stat = os.fstat(fd)
        if key.rsplit(':', 2)[-2:] != [str(stat.st_dev), str(stat.st_ino)]:
            raise ValueError('Device was replaced')
        yield Path('/proc/self/fd')/str(fd)
    finally:
        os.close(fd)


def cpu_knob(path, row):
    return path/('boost' if row['kind'] == 'boost' else 'scaling_governor')


def restore(root, uid, key):
    saved = leases(root, uid)
    rec = saved.get(key)
    if not rec:
        raise ValueError('No owned setting for this device')
    match = next(((path, row) for path, row in hardware() if row['id'] == key), None)
    if match:
        path, row = match
        with device_path(path, key) as path:
            if row['kind'] != 'gpu':
                if read(cpu_knob(path, row)) == rec['after']:
                    write(cpu_knob(path, row), rec['before'])
            elif read(path/'power_dpm_force_performance_level') == 'manual':
                current = profile_value(path)
                if current in (rec['before'], rec['after']):
                    if current != rec['before']:
                        write(path/'pp_power_profile_mode', rec['before'], lambda: profile_value(path))
                    if rec['dpm'] != 'manual':
                        write(path/'power_dpm_force_performance_level', rec['dpm'])
    del saved[key]
    save(journal(root, uid), saved)
    return {}


def retire(root, uid):
    (root/f'target-{uid}.json').unlink(missing_ok=True)
    errors = []
    for key in leases(root, uid):
        try:
            restore(root, uid, key)
        except (ValueError, OSError) as e:
            errors.append(str(e))
    if errors:
        raise ValueError(', '.join(errors))
    return {}


def apply(root, uid, args, snapshot):
    action = args['action']
    if action == 'restore':
        return restore(root, uid, args['id'])
    state = snapshot()
    if not state['enabled'] or not (root/f'enabled-{uid}').exists():
        raise ValueError('The Performance panel requires an enabled, compatible native owner')
    if action in ('follow', 'pin', 'pin-app'):
        if state.get('window_target_version') != 1:
            raise ValueError('Window pinning requires the window-target protocol')
        target = root/f'target-{uid}.json'
        if action == 'follow':
            target.unlink(missing_ok=True)
            return {}
        app_pin = action == 'pin-app'
        if app_pin and state.get('app_target_version') != 1:
            raise ValueError('Running app pinning requires the app-target protocol')
        focus = json.loads(read(FOCUS))
        window = args['window']
        now = int(time.clock_gettime(time.CLOCK_BOOTTIME)*1000)
        if (focus['uid'] != uid or state['daemon_generation'] != window['generation']
                or focus['daemon_generation'] != window['generation'] or not focus['fresh']
                or (not app_pin and str(focus['epoch']) != window['epoch'])
                or not focus['received_boottime_ms'] <= now < focus['valid_until_boottime_ms']):
            raise ValueError('Window list expired')
        for w in focus['windows']:
            if (w['uid'] == uid and w['pid'] == window['pid'] and str(w['start_ticks']) == window['birth']
                    and w['app_id'] == window['app']):
                record = dict(generation=window['generation'], pid=w['pid'], birth=w['start_ticks'], app=w['app_id'])
                if app_pin:
                    if not w.get('instance') or w['instance'] != window.get('instance'):
                        continue
                    record['instance'] = w['instance']
                else:
                    if w['window_slot'] != window['slot'] or str(w['first_sequence']) != window['first']:
                        continue
                    record.update(slot=w['window_slot'], epoch=focus['epoch'], first=w['first_sequence'])
                save(target, record)
                return {}
        raise ValueError('Selected window exited')
    if action != 'hardware':
        raise ValueError('Unknown panel action')
    key, value = args['id'], args['value']
    saved = leases(root, uid)
    if key in saved:
        raise ValueError('Restore this setting before choosing another')
    for path, row in hardware():
        if key != row['id']:
            continue
        if value not in row['choices'] or row['current'] != args['before'] or not row['current']:
            raise ValueError('Device choices changed. Refresh and select again.')
        if row['kind'] == 'cpu' and row['current'] == 'userspace':
            raise ValueError('Preserving the custom userspace clock')
        if row['kind'] == 'gpu' and ((root/f'hardware-{uid}.json').exists()
                or row['dpm'] != args.get('dpm') or row['dpm'] not in ('auto', 'manual')):
            raise ValueError('GPU clock mode changed or is owned by the high-clock boost')
        if value == row['current'] and (row['kind'] != 'gpu' or row['dpm'] == 'manual'):
            return {}
        with device_path(path, key) as path:
            if row['kind'] == 'gpu':
                if row['names'].get(row['current']) == 'CUSTOM':
                    raise ValueError('Preserving the custom GPU profile')
                if profile_value(path) != row['current'] or read(path/'power_dpm_force_performance_level') != row['dpm']:
                    raise ValueError('GPU profile or mode changed')
            elif read(cpu_knob(path, row)) != row['current']:
                raise ValueError('CPU setting changed')
            saved[key] = dict(before=row['current'], after=value, dpm=row.get('dpm'))
            save(journal(root, uid), saved)
            try:
                if row['kind'] != 'gpu':
                    write(cpu_knob(path, row), value)
                else:
                    if row['dpm'] != 'manual':
                        write(path/'power_dpm_force_performance_level', 'manual')
                    write(path/'pp_power_profile_mode', value, lambda: profile_value(path))
            except (ValueError, OSError):
                restore(root, uid, key)
                raise
        return {}
    raise ValueError('Selected device disappeared')
