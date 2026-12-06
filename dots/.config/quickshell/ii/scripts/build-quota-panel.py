#!/usr/bin/python3
"""Translate explicit panel actions into the installed build-quota CLI."""
import json
from pathlib import Path
import re
import shlex
import subprocess
import sys
import time

CLI = str(Path.home()/'.local/bin/build-quota')
JOB_ACTIONS = ('limit', 'inherit', 'boost', 'pause', 'resume')


def call(*args, structured=False):
    cmd = [CLI, *args] + (['--json'] if structured else [])
    p = subprocess.run(cmd, text=True, capture_output=True, timeout=20)
    if p.returncode:
        raise ValueError(p.stderr.strip() or p.stdout.strip() or 'Build Quota request failed')
    return json.loads(p.stdout) if structured else (p.stdout.strip() or 'Request completed')


def job_id(a):
    value = a.get('target', '')
    if not isinstance(value, str) or not re.fullmatch(r'p:\d+:\d+|u:[^/\s:]+:[a-fA-F0-9]{32}', value):
        raise ValueError('Select a current build')
    rows = call('jobs', structured=True)['jobs']
    if not any(j['id'] == value for j in rows):
        raise ValueError('Selected build exited. Refresh the job list.')
    return value


def queue_id(a):
    if not re.fullmatch(r'[0-9a-f]{32}', a.get('id','')):
        raise ValueError('Select a queue record')
    return a['id']


def details(a):
    section = a['section']
    if section == 'jobs':
        data = call('jobs', '--sort', a.get('sort','cpu'), structured=True)
        now = time.clock_gettime(time.CLOCK_BOOTTIME)
        for job in data['jobs']:
            job.pop('members', None)
            pause = job.get('pause') or {}
            if pause.get('until') is not None:
                job['pause_seconds'] = max(0, int(pause['until'] - now))
            job['display'] = usage_result(job)
        return data
    if section == 'queue':
        data = call('queue','list',structured=True)
        # The picker needs identifiers and phases. Detailed results load on demand.
        return dict(enabled=data['enabled'], total=data['total'],
                    jobs=[{k:r.get(k) for k in ('id','phase','name','owner','execution_started')} for r in data['jobs']],
                    continuations=[dict(id=r['id'], status=r['status']) for r in data['continuations']])
    if section == 'games':
        return call('games','visible',structured=True)
    return call('status', structured=True)


def command(a):
    action = a['action']
    if action in ('on','off','verify','sync'):
        return [action]
    if action == 'fixed':
        count = int(a['cores'])
        if count < 1:
            raise ValueError('Reserve at least one physical core')
        return ['fixed','--reserve-cores',str(count)]
    if action in ('add','remove'):
        value = a['app'].strip()
        if not value or value.startswith('-'):
            raise ValueError('Enter the exact app ID')
        return ['games',action,value]
    if action in JOB_ACTIONS:
        target = 'all' if action != 'boost' and a.get('target') == 'all' else job_id(a)
        args = [action,target]
        if action == 'limit':
            count = int(a['cpus'])
            if count < 1:
                raise ValueError('Choose one or more logical CPUs')
            args.append(str(count))
        if action == 'pause':
            duration = a['duration'].strip()
            if a.get('untilResume') is not True:
                if not duration:
                    raise ValueError('Enter the pause duration')
                args.extend(['--for', duration])
            if a.get('future') and target == 'all':
                args.append('--future')
        return args
    if action in ('dispatch-on','dispatch-off'):
        return ['queue',action.split('-')[1]]
    if action in ('result','cancel','follow-result','follow-cancel'):
        identity = queue_id(a)
        if action == 'cancel':
            record = call('queue','result',identity,structured=True)
            if record.get('phase') != 'queued' or record.get('execution_started') is not False:
                raise ValueError('Only a pending build can be cancelled')
        return ['queue',action,identity,'--json']
    if action == 'follow':
        thread = a['thread'].strip()
        reason = a['reason'].strip()
        if not re.fullmatch(r'[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}',thread) or not reason:
            raise ValueError('Enter an owning thread UUID and a continuation reason')
        if a.get('unit'):
            manager = a.get('manager','user')
            if manager not in ('user','system'):
                raise ValueError('Invalid unit manager')
            source = ['--unit',a['unit'],'--manager',manager]
        else:
            source = ['--job',queue_id(a)]
        return ['queue','follow',*source,'--thread',thread,'--reason',reason,'--json']
    if action in ('run','enqueue'):
        argv = shlex.split(a['command'])
        if not argv:
            raise ValueError('Enter an executable and its arguments')
        args = [action]
        if a.get('name'):
            args.extend(['--name',a['name']])
        if action == 'enqueue':
            if not a.get('name') or not a.get('key') or not Path(a['cwd']).is_absolute():
                raise ValueError('Enter a name, a stable queue key and an absolute working directory')
            args.extend(['--key',a['key'],'--cwd',a['cwd']])
            for field, flag in [('owner','--owner'),('lock','--wait-lock'),('guard','--guard-file'),
                                ('minimum','--min-available-mib')]:
                if a.get(field):
                    args.extend([flag,a[field]])
            for field, flag in [('outputs','--output'),('environment','--env')]:
                for value in a.get(field,'').splitlines():
                    if value.strip():
                        args.extend([flag,value.strip()])
            if a.get('quiet'):
                args.append('--no-notify')
            args.append('--json')
        elif a.get('cpus'):
            args.extend(['--cpus',str(a['cpus'])])
        return args + ['--',*argv]
    raise ValueError('Unknown build action')


def elapsed(seconds):
    if seconds is None:
        return 'Unavailable'
    if 0 < seconds < 1:
        return '<1 s'
    hours, rest = divmod(int(seconds), 3600)
    minutes, seconds = divmod(rest, 60)
    return ' '.join(f'{value} {unit}' for value, unit in
                    ((hours, 'h'), (minutes, 'min'), (seconds, 's')) if value) or '0 s'


def memory_size(value):
    if value is None:
        return 'Unavailable'
    for unit in ('B', 'KiB', 'MiB', 'GiB', 'TiB', 'PiB'):
        if value < 1024 or unit == 'PiB':
            return f'{value:.1f}'.removesuffix('.0') + ' ' + unit
        value /= 1024


def usage_result(job):
    name = job['name']
    project = job.get('project')
    label = f"{name} · PID {job['pid']}"
    usage = job.get('usage') or {}
    facts = [('Total CPU time', elapsed(usage.get('cpu_seconds'))),
             ('Elapsed time', elapsed(usage.get('elapsed_seconds')))]
    for label_text, field in (('RAM now', 'memory_bytes'), ('Peak RAM', 'memory_peak_bytes'),
                              ('Swap', 'swap_bytes'), ('Disk read', 'io_read_bytes'),
                              ('Disk written', 'io_write_bytes')):
        facts.append((label_text, memory_size(usage.get(field))))
    cpus = job.get('allowed_cpus') or []
    facts.append(('Logical CPUs available', str(len(cpus)) if cpus else 'Unavailable'))
    if cpus:
        facts.append(('CPU IDs', ', '.join(map(str, cpus))))
    choice = job.get('cpu_choice')
    if choice == 'boost':
        policy = 'Build CPU cap removed'
    elif isinstance(choice, int) and choice > 0:
        policy = f'Up to {choice} logical CPU{"s" if choice != 1 else ""}'
    else:
        policy = 'Follow the active policy'
    facts.append(('CPU policy', policy))
    pause = job.get('pause')
    if pause:
        if pause.get('source') == 'focus':
            duration = 'While a protected game is active'
        elif job.get('pause_seconds') is not None:
            duration = elapsed(job['pause_seconds']) + ' remaining'
        else:
            duration = 'Until resumed'
        facts.append(('Pause requested', duration))
    for label_text, field in (('Paused by Build Quota', 'owned_stops'), ('Pending stops', 'pending_stops'),
                              ('Paused externally', 'external_stops'), ('Unverified processes', 'unverified_members')):
        if job.get(field):
            facts.append((label_text, str(job[field])))
    source = usage.get('source')
    note = 'Live processes only. RAM sums resident memory and can count shared pages twice.' if source == 'live-processes' else ''
    return dict(id=job['id'], label=label, project=project if project and project != name else '', facts=facts, note=note)


def job_result(request):
    action = request['action']
    shared = request['target'] == 'all'
    target = 'current and new builds' if shared else 'the selected build'
    if action == 'limit':
        count = int(request['cpus'])
        title = 'CPU limit saved'
        subject = 'Current and new builds can' if shared else 'The selected build can'
        summary = f"{subject} use up to {count} logical CPU{'s' if count != 1 else ''}."
    elif action == 'inherit':
        title = 'CPU policy restored'
        summary = ('Current and new builds follow the shared CPU policy.' if shared
                   else 'The selected build follows the shared CPU policy.')
    elif action == 'boost':
        title = 'Build CPU cap removed'
        summary = 'Build Quota released its CPU limit for the selected build.'
    elif action == 'pause':
        title = 'Pause requested'
        target = ('current and future builds' if request.get('future') else 'current builds') if shared else target
        when = 'until manual resume' if request.get('untilResume') else 'for ' + request['duration'].strip()
        summary = f'Pause {target} {when}.'
    else:
        title = 'Resume requested'
        summary = 'Released Build Quota pauses for ' + ('all builds.' if shared else 'the selected build.')

    # A successful mutation has already run. Read its result without repeating
    # the action, even when the build exits or a follow-up read fails.
    detail = None
    jobs = []
    note = ''
    try:
        detail = details(dict(section='jobs', sort=request.get('sort', 'cpu')))
        jobs = [job['display'] for job in detail['jobs'] if shared or job['id'] == request['target']]
        if not jobs:
            note = 'No active builds found.' if shared else 'The selected build is no longer in the running list.'
    except (OSError, ValueError, KeyError, subprocess.SubprocessError) as error:
        note = 'Build usage could not be refreshed. ' + str(error)

    # The installed panel also consumes the plain-text form until its next QML reload.
    lines = [title, summary]
    if note:
        lines.append(note)
    for job in jobs[:3]:
        lines.extend(['', job['label']])
        if job['project']:
            lines.append(job['project'])
        lines.extend(f'{label} · {value}' for label, value in job['facts'])
        if job['note']:
            lines.append(job['note'])
    if len(jobs) > 3:
        lines.extend(['', f'{len(jobs) - 3} more builds in the running builds picker.'])
    return dict(message='\n'.join(lines), report=dict(title=title, summary=summary, note=note, jobs=jobs), detail=detail)


def receipt(record):
    phase = record.get('phase') or record.get('status') or 'unknown'
    lines = [f'{record.get("name") or "Record"} · {phase}', 'ID ' + record['id']]
    if record.get('reason'):
        lines.append(record['reason'])
    if 'execution_started' in record:
        lines.append('Command started' if record['execution_started'] else 'Command has not started')
    if 'exit_code' in record:
        lines.append('Exit code ' + str(record['exit_code']))
    for path in record.get('expected_outputs', []):
        result = record.get('outputs', {}).get(path, {})
        status = ('awaiting observation' if 'exists' not in result else 'missing' if not result['exists']
                  else 'changed' if result.get('changed_since_start') else 'present, unchanged')
        lines.append(f'{status} · {path}')
    if record.get('log_path'):
        lines.append('Log · ' + record['log_path'])
    spec = record.get('spec', {})
    if spec.get('thread'):
        lines.extend(['Owning thread · ' + spec['thread'], spec.get('reason', '')])
    if record.get('outcome'):
        lines.append(record['outcome'])
    return dict(id=record['id'], phase=phase, execution_started=record.get('execution_started'),
                owner=record.get('owner',''), message='\n'.join(lines))


def main(a):
    if a['action'] == 'status':
        return call('status',structured=True)
    if a['action'] == 'details':
        return details(a)
    args = command(a)
    if a.get('preview') or a['action'] == 'run':
        return dict(message=shlex.join(['build-quota',*args]))
    response = call(*args)
    if a['action'] in JOB_ACTIONS:
        return job_result(a)
    if '--json' in args and a['action'] in ('enqueue','result','cancel','follow','follow-result','follow-cancel'):
        return receipt(json.loads(response))
    return dict(message=response)


if __name__ == '__main__':
    try:
        print(json.dumps(main(json.loads(sys.stdin.readline(131072)))))
    except (ValueError, OSError, KeyError, subprocess.SubprocessError) as error:
        print(json.dumps(dict(error=str(error))))
        sys.exit(1)
