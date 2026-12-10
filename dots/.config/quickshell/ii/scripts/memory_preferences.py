"""Memory Tools controls shared by the panel, shortcut and background runner."""
import contextlib
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile

LOCAL = Path('/usr/local/bin/memory-tool-apply')
NATIVE_HELPERS = (Path('/usr/local/libexec/cryod-desktop/memory-tool-apply'),
                  Path('/usr/lib/cryod-desktop/memory-tool-apply'))


def installed_native_helper(helpers):
    installed = [path for path in helpers if path.is_file()]
    if len(installed) < 2:
        return installed[0] if installed else helpers[0]
    try:
        start = subprocess.run(['systemctl', 'show', 'cryod.service', '-p', 'ExecStart', '--value'],
                               capture_output=True, text=True, timeout=3, check=True).stdout
    except (OSError, subprocess.SubprocessError):
        return None
    executables = re.findall(r'\bpath=([^\s;]+)', start)
    matches = [path for path in installed if str(path.with_name('cryod-desktop')) in executables]
    return matches[0] if len(matches) == 1 else None


NATIVE = installed_native_helper(NATIVE_HELPERS)
NATIVE_CLI = NATIVE.with_name('memory-tools.sh') if NATIVE else None
SETTINGS = Path(os.environ.get('XDG_CONFIG_HOME') or Path.home()/'.config')/'memory-tools'
INT_MAX = 2_147_483_647
AGES = {'cold': 86400, 'idle': 1800, 'huge-idle': 10800}
MODES = ['auto', 'cold', 'idle', 'huge', 'huge-idle', 'incompressible', 'all']
ACTIONS = {**{'writeback-'+m: ('Writeback', 'Write '+m.replace('-', ' ')+' pages') for m in MODES},
           'writeback-quota-reset': ('Writeback', 'Reset write allowance'),
           'recompress-run': ('Recompression', 'Recompress pages'),
           'compact-memory': ('Reclaim', 'Compact physical RAM'),
           'compact-zram': ('Reclaim', 'Compact the ZRAM allocator'),
           'drop-caches': ('Reclaim', 'Drop clean caches'),
           'gpu-evict': ('GPU', 'Evict VRAM to system RAM'),
           'gpu-report': ('GPU', 'Show VRAM usage'),
           'recompress-cycle': ('Recompression', 'Select next tier')}
ACTIONS['writeback-auto'] = ('Writeback', 'Auto · all eligible pages')
DESCRIPTIONS = {'writeback-auto': 'Manual rescue pass. Marks resident ZRAM pages idle and writes eligible pages to the backing device, including after the guarded allowance is exhausted.',
                'writeback-all': 'Emergency mode bypasses the ordinary write allowance.',
                'writeback-quota-reset': 'Starts a new allowance window. Lifetime device writes are retained.',
                'gpu-evict': 'Moves evictable GPU buffers to system memory. Graphics can stutter.'}


def native_active():
    if NATIVE is not None and not NATIVE.is_file():
        return False
    active = subprocess.run(['systemctl', 'is-active', '--quiet', 'cryod.service'], timeout=3).returncode == 0
    if active and NATIVE is None:
        raise ValueError('Both CryoD helper layouts are installed. Could not match the active service executable.')
    return active


def policy_path(native):
    return Path('/etc/cryod-desktop' if native else '/etc/vmatlas')/'zram-tiers.conf'


def cli():
    return NATIVE_CLI if NATIVE_CLI and NATIVE_CLI.is_file() else Path.home()/'.local/bin/memory-tools.sh'


def atomic(path, data):
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        temp = Path(f.name)
        try:
            f.write(data.encode())
            f.flush()
            os.replace(temp, path)
        finally:
            temp.unlink(missing_ok=True)


@contextlib.contextmanager
def locked(directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (directory/'.panel.lock').open('a') as f:
        fcntl.flock(f, fcntl.LOCK_EX)
        if directory == SETTINGS:
            # Java FileChannel uses POSIX record locks. Keep the flock for older panels.
            fcntl.lockf(f, fcntl.LOCK_EX)
        yield


def manual():
    try:
        saved = json.loads((SETTINGS/'panel.json').read_text())
        if not isinstance(saved, dict):
            raise ValueError('Invalid Memory Tools preferences')
    except FileNotFoundError:
        saved = {}
    try:
        tier = (SETTINGS/'recompress-mode').read_text().strip()
    except FileNotFoundError:
        tier = 'tier1'
    saved['RECOMPRESS_TIER'] = tier if tier in ('tier1','tier2','tier3') else 'tier1'
    return saved


def schema(native):
    saved = manual()
    config = policy_path(native)
    policy = {}
    if config.is_file():
        for line in config.read_text().splitlines():
            k, sep, v = line.partition('=')
            if sep and v.strip().isdigit():
                policy[k] = int(v.strip())
    rows = []
    def choice(k, label, group, choices, default):
        rows.append(dict(key=k, label=label, group=group, type='enum', choices=choices, value=saved.get(k, default)))
    def integer(k, label, group, default, unit, lower=0, upper=INT_MAX, source=saved):
        rows.append(dict(key=k, label=label, group=group, type='int', value=source.get(k, default),
                         unit=unit, min=lower, max=upper))
    choice('WRITEBACK_MODE', 'Writeback tile action', 'Manual writeback', MODES, 'auto')
    for m, age in AGES.items():
        integer('AGE_'+m.upper().replace('-','_'), m.title()+' page age', 'Manual writeback', age, 's', 1)
    choice('RECOMPRESS_TIER', 'Compressor tier', 'Manual recompression', ['tier1','tier2','tier3'], 'tier1')
    choice('RECOMPRESS_SCOPE', 'Page selection', 'Manual recompression', ['tier-default','idle','huge-idle','huge','all'], 'tier-default')
    integer('RECOMPRESS_AGE', 'Override idle age (0 uses tier default)', 'Manual recompression', 0, 's')
    integer('RECOMPRESS_MAX_PAGES', 'Page budget (0 uses helper default)', 'Manual recompression', 0, 'pages')
    for t in range(1,4):
        for suffix,label,unit in [('INTERVAL','Minimum pass interval','s'),('IDLE_AGE','Page idle age','s'),('BUDGET_MIB','Pass budget','MiB')]:
            k = f'TIER{t}_{suffix}'
            if k in policy:
                integer(k,label,f'Automatic tier {t}',0,unit,source=policy)
    group = 'Automatic writeback'
    if 'WRITEBACK_ENABLED' in policy:
        rows.append(dict(key='WRITEBACK_ENABLED',label='Enable automatic writeback',group=group,type='bool',value=bool(policy['WRITEBACK_ENABLED'])))
    for k,label,unit in [('LOW_RATIO','Lower ZRAM trigger','%'),('HIGH_RATIO','Upper ZRAM trigger','%'),
                         ('COOLDOWN','Lower trigger cooldown','s'),('MAX_GPU_BUSY','Maximum GPU busy','%'),
                         ('MAX_IO_STALL','Maximum I/O stall','%'),('PASS_MIB','Per-pass allowance','MiB'),
                         ('BOOT_QUOTA_MIB','Allowance since reset','MiB'),('IDLE_AGE','Minimum page idle age','s')]:
        key='WRITEBACK_'+k
        if key in policy:
            integer(key,label,group,0,unit,upper=100 if unit=='%' else INT_MAX,source=policy)
    return rows


def validate(row, value):
    if row['type']=='bool':
        values={'true':1,'false':0,'1':1,'0':0}
        if str(value).lower() in values:
            return values[str(value).lower()]
    elif row['type']=='enum':
        if value in row['choices']:
            return value
    elif str(value).isascii() and str(value).isdigit() and len(str(value)) <= 10:
        n=int(value)
        if row['min']<=n<=row['max']:
            return n
    raise ValueError('Invalid value for '+row['label'])


def set_policy_value(key, value, native):
    command = [str(cli()), 'policy', 'set', key, str(value)]
    result = subprocess.run(command, capture_output=True, text=True, timeout=12)
    if result.returncode:
        raise ValueError((result.stderr or result.stdout).strip()[-400:])
    if next(row for row in schema(native) if row['key'] == key)['value'] != value:
        raise ValueError('Policy readback did not match ' + key)


def save_automatic(edits, native):
    if not isinstance(edits, dict) or not edits:
        raise ValueError('Choose one or more policy changes')
    with locked(SETTINGS):
        rows = {row['key']: row for row in schema(native) if row['group'].startswith('Automatic')}
        if edits.keys() - rows.keys():
            raise ValueError('Unknown automatic policy setting')
        changes = {}
        for key, edit in edits.items():
            row = rows[key]
            if not isinstance(edit, dict) or set(edit) != {'before', 'value'}:
                raise ValueError('Invalid change for ' + row['label'])
            value = validate(row, edit['value'])
            if key.endswith('_BUDGET_MIB') and value == 0:
                raise ValueError('Tier batch must be at least 1 MiB')
            if row['value'] != value:
                if row['value'] != validate(row, edit['before']):
                    raise ValueError(row['label'] + ' changed elsewhere. Reload the policy.')
                changes[key] = value
        after = {key: row['value'] for key, row in rows.items()} | changes
        if after.get('WRITEBACK_LOW_RATIO', 0) > after.get('WRITEBACK_HIGH_RATIO', 100):
            raise ValueError('The lower trigger exceeds the upper trigger')
        keys = list(changes)
        if 'WRITEBACK_HIGH_RATIO' in changes and changes['WRITEBACK_HIGH_RATIO'] > rows['WRITEBACK_HIGH_RATIO']['value']:
            keys.remove('WRITEBACK_HIGH_RATIO')
            keys.insert(0, 'WRITEBACK_HIGH_RATIO')
        for index, key in enumerate(keys):
            try:
                current = next(row['value'] for row in schema(native) if row['key'] == key)
                if current != rows[key]['value']:
                    raise ValueError('setting changed during save')
                set_policy_value(key, changes[key], native)
            except (ValueError, OSError, subprocess.SubprocessError) as error:
                raise ValueError(f'Saved {index} of {len(keys)} changes. {key}: {error}') from error
        return f'Saved {len(keys)} changes'


def change(key, value, native):
    with locked(SETTINGS):
        row=next((r for r in schema(native) if r['key']==key), None)
        if row is None:
            raise ValueError('Unknown preference')
        value=validate(row,value)
        if row['group'].startswith('Automatic'):
            set_policy_value(key, value, native)
        elif key=='RECOMPRESS_TIER':
            atomic(SETTINGS/'recompress-mode',value+'\n')
        else:
            saved=manual()
            saved.pop('RECOMPRESS_TIER')
            saved[key]=value
            atomic(SETTINGS/'panel.json',json.dumps(saved)+'\n')


def resolve(action, arg, native):
    rows = {}
    def setting(key):
        if not rows:
            rows.update((row['key'], row) for row in schema(native))
        row = rows[key]
        return validate(row, row['value'])

    if action=='writeback-selected':
        action='writeback-'+setting('WRITEBACK_MODE')
    if action not in ACTIONS:
        raise ValueError('Unknown memory action')
    helper=NATIVE if native and (action.startswith('writeback-') or action=='recompress-run') else LOCAL
    if action == 'recompress-run' and isinstance(arg, list):
        if len(arg) not in (3, 4):
            raise ValueError('Expected recompression mode, priority, age and optional page budget')
        mode, priority, age = arg[:3]
        if mode not in ('tier1','tier2','tier3','idle','huge-idle','huge','all') or priority not in ('1','2','3'):
            raise ValueError('Unknown recompression mode or priority')
        if mode.startswith('tier') and priority != mode[-1]:
            raise ValueError('The selected tier requires its matching priority')
        if age != '':
            age = str(validate(dict(type='int', min=0, max=INT_MAX, label='page age'), age))
        args = [str(helper), 'recompress', mode, priority, age]
        if len(arg) == 4:
            args.append(str(validate(dict(type='int', min=1, max=INT_MAX, label='page budget'), arg[3])))
        return action, args
    if arg is not None and action not in {'writeback-'+m for m in AGES}:
        raise ValueError('This action takes no argument')
    if action.startswith('writeback-'):
        mode=action.removeprefix('writeback-')
        # The kernel's all-eligible pass covers both incompressible and
        # compressed pages. A nonzero huge-page count says nothing about the
        # remaining reclaimable pool. Keep explicit age/scope choices intact.
        args=['writeback', 'all' if mode=='auto' else mode]
        if mode in AGES:
            age=setting('AGE_'+mode.upper().replace('-','_')) if arg is None else validate({'type':'int','min':1,'max':INT_MAX,'label':'page age'},arg)
            args.append(str(age))
    elif action=='recompress-run':
        tier=setting('RECOMPRESS_TIER')
        mode=setting('RECOMPRESS_SCOPE')
        args=['recompress', tier if mode=='tier-default' else mode,tier[-1],str(setting('RECOMPRESS_AGE') or {'tier1':1800,'tier2':10800,'tier3':43200}[tier])]
        pages=setting('RECOMPRESS_MAX_PAGES')
        if pages:
            args.append(str(pages))
    else:
        args=[action]
    return action,[str(helper),*args]
