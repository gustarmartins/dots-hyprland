#!/usr/bin/python3
"""Run each panel action in its own named system service and retain its real exit."""
import json
from html import escape
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import time
import uuid

import memory_preferences as pref
import memory_history
from memory_results import snapshot, describe
from memory_terminal import terminal_report

RUN = Path(os.environ.get('XDG_RUNTIME_DIR') or '/run/user/'+str(os.getuid()))/'memory-tools-panel'
THIS = Path(__file__).resolve()
SYSTEMCTL = '/usr/bin/systemctl'
SYSTEMD_RUN = '/usr/bin/systemd-run'
SUDO = ['/usr/bin/sudo', '-n', '--']


def unit(token):
    if not re.fullmatch('[0-9a-f]{32}', token):
        raise ValueError('Invalid operation ID')
    return f'memory-tools-u{os.getuid()}-{token}.service'


def paths(token):
    unit(token)
    return RUN/(token+'.json'), RUN/(token+'.cancel')


def read_unit(name):
    required = ('LoadState','ActiveState','MainPID','InvocationID','SubState','ControlGroup')
    p = subprocess.run([SYSTEMCTL, 'show', name, '-p', ','.join(required)],
                       capture_output=True, text=True, timeout=5)
    state = dict(line.split('=',1) for line in p.stdout.splitlines() if '=' in line)
    if (p.returncode and not (p.returncode == 4 and state.get('LoadState') == 'not-found')) or not all(k in state for k in required):
        raise ValueError(p.stderr.strip() or 'System manager returned incomplete operation status')
    return state


def process_birth(pid):
    try:
        return Path('/proc',str(int(pid)),'stat').read_text().rsplit(')',1)[1].split()[19]
    except (FileNotFoundError,IndexError,ValueError):
        return None


def operations():
    if not RUN.is_dir():
        return []
    rows=[]
    for path in sorted(RUN.glob('*.json')):
        try:
            r=json.loads(path.read_text())
        except FileNotFoundError:
            continue
        _, marker=paths(path.stem)
        try:
            stop = marker.read_text()
        except FileNotFoundError:
            stop = ''
        pending = stop in ('requested','accepted')
        error = stop.removeprefix('error: ') if stop.startswith('error: ') else ''
        try:
            state=read_unit(unit(path.stem))
        except (OSError,ValueError,subprocess.SubprocessError) as exc:
            rows.append(dict(id=path.stem, action=r['action'], label=pref.ACTIONS[r['action']][1],
                             state='Status unavailable', canCancel=not pending, detail=str(exc)))
            continue
        pid=state.get('MainPID','0')
        supervisor = r.get('supervisor')
        retired = state['ActiveState'] in ('failed','inactive') and pid == '0' and not state['ControlGroup']
        if supervisor and retired and process_birth(supervisor)!=r.get('birth'):
            # Recover a stale user receipt after its supervisor and root unit are both gone.
            with pref.locked(RUN):
                if path.is_file() and json.loads(path.read_text())==r:
                    path.unlink()
                    marker.unlink(missing_ok=True)
            continue
        rows.append(dict(id=path.stem, action=r['action'], label=pref.ACTIONS[r['action']][1],
                         state='Stopping' if pending else ('Running' if pid!='0' else 'Starting or finishing'),
                         canCancel=not pending, detail=('PID '+pid if pid!='0' else '')+
                         (' · Waiting for kernel and cleanup' if pending else error)))
    return rows


def status():
    native=pref.native_active()
    actions=[]
    for key,(group,label) in pref.ACTIONS.items():
        helper=pref.NATIVE if native and (key.startswith('writeback-') or key=='recompress-run') else pref.LOCAL
        available = os.access(helper,os.X_OK)
        if key=='gpu-evict' or key=='gpu-report':
            available = available and any(Path('/sys/class/drm').glob('card*/device/mem_info_vram_used'))
        actions.append(dict(id=key,group=group,label=label,available=available,description=pref.DESCRIPTIONS.get(key,'')))
    warning = ''
    try:
        recent = memory_history.read(memory_history.FILE)[:1]
        try:
            warning = (RUN/'history-error').read_text()[:400]
        except FileNotFoundError:
            pass
    except (OSError, ValueError) as error:
        recent = []
        warning = 'Memory action history unavailable: ' + str(error)
    return dict(ok=True, preferences=pref.schema(native), actions=actions, operations=operations(),
                recent=recent, historyError=warning)


def retain(token, action, before, after, output, outcome, code, origin, command):
    warning = ''
    try:
        event = memory_history.result(token, action, before, after, output, outcome, code, origin, command)
        memory_history.save(event)
    except (OSError, TypeError, ValueError, KeyError) as error:
        warning = 'Could not save memory action history: ' + str(error)
        print(warning, file=sys.stderr, flush=True)
    try:
        if warning:
            RUN.mkdir(mode=0o700, parents=True, exist_ok=True)
            pref.atomic(RUN/'history-error', warning[:400])
        else:
            (RUN/'history-error').unlink(missing_ok=True)
    except OSError as error:
        print('Memory Tools history status: ' + str(error), file=sys.stderr, flush=True)
    return warning


def notify(action,before,after,log,outcome,history_error=''):
    title,body=describe(action,before,after,log,outcome)
    if history_error:
        body += '\n' + escape(history_error)
    subprocess.run(['/usr/bin/notify-send','-a','Memory Tools','-u','critical' if outcome=='failed' else 'normal',
                    '-t','7500','--',title,body], timeout=5, capture_output=True)


def stop_service(name):
    # The system manager owns the root helper and every descendant in this unit.
    # TERM allows writeback's EXIT guard to re-arm; never escalate to KILL.
    p=subprocess.run([*SUDO,SYSTEMCTL,'stop','--no-block',name],capture_output=True,text=True,timeout=8)
    if p.returncode:
        raise ValueError((p.stderr or 'Could not request stop').strip())


def terminal_quota(helper):
    try:
        result=subprocess.run([*SUDO,helper,'status','writeback'],capture_output=True,text=True,timeout=2)
        if result.returncode==0:
            fields=dict(line.split('=',1) for line in result.stdout.splitlines() if '=' in line)
            used,total=int(fields['quota_used_pages']),int(fields['boot_quota_pages'])
            if used>=0 and total>0:
                return used,total
    except (OSError,subprocess.SubprocessError,KeyError,ValueError):
        pass
    return None


def writeback_tile():
    action, command = pref.resolve('writeback-selected', None, pref.native_active())
    mode = action.removeprefix('writeback-')
    rescue = mode in ('auto', 'all')
    age = command[3:]  # The helper takes seconds only for age-based selections.
    label = mode.replace('-', ' ').capitalize()
    if rescue:
        label += ' · bypasses guarded quota'
    elif age:
        label += ' · ' + age[0] + ' s'
    quota = terminal_quota(command[0])
    allowance = 'Guarded boot allowance unavailable.'
    if quota is not None:
        used, total = quota
        pages_per_mib = 1024 ** 2 // 4096
        allowance = f'{used / pages_per_mib:,.1f} of {total / pages_per_mib:,.1f} MiB of the guarded boot allowance used.'
    return dict(ok=True, label=label, allowance=allowance, rescue=rescue,
                capReached=bool(quota and quota[0] >= quota[1]), request=['run', action, *age])


def worker(token, foreground=False, oneline=False, color=False):
    record,marker=paths(token)
    with pref.locked(RUN):
        r=json.loads(record.read_text())
        if 'supervisor' in r:
            raise ValueError('This operation already has a supervisor')
        r.update(supervisor=os.getpid(),birth=process_birth(os.getpid()))
        pref.atomic(record,json.dumps(r)+'\n')
    action=r['action']
    def interrupted(signum, stack):
        # The manager may have already accepted a stop from another caller.
        # Create a request only when no existing stop record is present.
        try:
            with marker.open('x') as request:
                request.write('requested')
        except FileExistsError:
            pass
    if __name__ == '__main__':
        for signum in (signal.SIGINT,signal.SIGTERM,signal.SIGHUP):
            signal.signal(signum,interrupted)
    before=after={}
    output=''
    cmd=[]
    outcome='failed'
    exit_code=1
    try:
        action,cmd=pref.resolve(action,r.get('arg'),pref.native_active())
        name=unit(token)
        before=snapshot(action)
        with pref.locked(RUN):
            if marker.is_file() and marker.read_text() in ('requested','accepted'):
                outcome='cancelled'
                exit_code=130
                return exit_code
        command=[*SUDO,SYSTEMD_RUN,'--quiet','--wait','--pipe','--collect',
                 '--service-type=exec','--unit='+name,
                 '-p','KillMode=control-group','-p','SendSIGKILL=no','-p','TimeoutStopSec=infinity',
                 '--',*cmd]
        # Keep collecting output until systemd-run reports that the entire unit is done.
        with subprocess.Popen(command,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,
                              stderr=subprocess.STDOUT,text=True,errors='replace',start_new_session=True) as process:
            while True:
                try:
                    output=process.communicate(timeout=.3)[0]
                    break
                except subprocess.TimeoutExpired:
                    with pref.locked(RUN):
                        if marker.exists() and marker.read_text()=='requested':
                            try:
                                dispatch_stop(name, marker)
                            except (ValueError,OSError,subprocess.SubprocessError) as exc:
                                pref.atomic(marker,'error: '+str(exc))
            exit_code=process.returncode
        # A separate cancel process can stop the unit before communicate wakes.
        # Wait for its system-manager acknowledgment before interpreting an exit.
        with pref.locked(RUN):
            stopped = marker.is_file() and marker.read_text()=='accepted'
        after=snapshot(action)
        outcome='cancelled' if stopped else ('completed' if exit_code==0 else 'failed')
        if stopped:
            exit_code=130
        return exit_code
    except (OSError,ValueError,subprocess.SubprocessError) as exc:
        output=str(exc)
        exit_code=1
        return exit_code
    finally:
        history_error = retain(token, action, before, after, output, outcome, exit_code,
                               'Terminal' if foreground else 'QuickShell', cmd)
        if foreground:
            try:
                quota=None
                if cmd and not oneline and action.startswith('writeback-') and 'bd_stat:' in output:
                    quota=terminal_quota(cmd[0])
                print(terminal_report(action,before,after,output,outcome,oneline=oneline,color=color,quota=quota),
                      flush=True)
            except OSError:
                pass
            except (KeyError,TypeError,ValueError,OverflowError) as error:
                # Formatting must not replace the worker's exit or skip retirement.
                try:
                    print(output or str(error),file=sys.stderr,flush=True)
                except OSError:
                    pass
        try:
            notify(action,before,after,output,outcome,history_error)
        except (OSError,subprocess.SubprocessError) as error:
            print('Memory Tools notification: '+str(error),file=sys.stderr)
        finally:
            with pref.locked(RUN):
                record.unlink(missing_ok=True)
                marker.unlink(missing_ok=True)


def begin(action,arg=None,foreground=False,oneline=False,color=False):
    native=pref.native_active()
    if action in ('gpu-report','recompress-cycle'):
        if arg is not None:
            raise ValueError('This action takes no argument')
        p=subprocess.run([str(pref.cli()),action],capture_output=True,text=True,timeout=10)
        if p.returncode:
            raise ValueError((p.stderr or p.stdout).strip())
        return p.stdout.strip()
    token=uuid.uuid4().hex
    origin='Terminal' if foreground else 'QuickShell'
    try:
        action,command=pref.resolve(action,arg,native)
    except (OSError,ValueError,subprocess.SubprocessError) as exc:
        if action in pref.ACTIONS:
            retain(token, action, {}, {}, str(exc), 'failed', 1, origin, [])
        raise
    # Retain the reviewed values. The worker validates them again using its fixed helper.
    if action == 'recompress-run':
        arg = command[2:]
    elif action.startswith('writeback-') and action.removeprefix('writeback-') in pref.AGES:
        arg = command[-1]
    record,marker=paths(token)
    with pref.locked(RUN):
        pref.atomic(record,json.dumps(dict(action=action,arg=arg))+'\n')
    if foreground:
        print(f'{pref.ACTIONS[action][1]} · {token} · Ctrl+C to request stop',file=sys.stderr,flush=True)
        raise SystemExit(worker(token,True,oneline,color))
    try:
        subprocess.run([SYSTEMD_RUN,'--user','--quiet','--collect','--service-type=exec',
                        '--unit=memory-panel-worker-'+token,'--','/usr/bin/python3','-B',str(THIS),'worker',token],
                       check=True,capture_output=True,timeout=12)
    except (OSError,subprocess.SubprocessError) as exc:
        with pref.locked(RUN):
            if record.is_file() and 'supervisor' not in json.loads(record.read_text()):
                record.unlink()
                diagnostic = getattr(exc, 'stderr', None) or str(exc)
                if isinstance(diagnostic, bytes):
                    diagnostic = diagnostic.decode(errors='replace')
                retain(token, action, {}, {}, diagnostic, 'failed', 1, origin, [])
        raise
    return 'Started '+pref.ACTIONS[action][1]


def dispatch_stop(name,marker):
    state=read_unit(name)
    if state.get('ActiveState') in ('active','activating'):
        stop_service(name)
        pref.atomic(marker,'accepted')
    elif state.get('ActiveState')=='deactivating':
        pref.atomic(marker,'accepted')


def cancel(token):
    record,marker=paths(token)
    with pref.locked(RUN):
        if not record.exists():
            raise ValueError('This operation has already finished')
        if marker.exists() and marker.read_text()=='accepted':
            return 'Stopping. Waiting for the kernel and cleanup.'
        pref.atomic(marker,'requested')
        try:
            dispatch_stop(unit(token),marker)
        except (OSError,ValueError,subprocess.SubprocessError) as exc:
            pref.atomic(marker,'error: '+str(exc))
            raise
    return 'Stop requested. Waiting for the operation to finish.'


def main(argv):
    try:
        if argv == ['writeback-tile']:
            print(json.dumps(writeback_tile()))
            return 0
        if argv == ['history']:
            rows = memory_history.read(memory_history.FILE)
            for entry in rows:
                when = time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(entry['unix']))
                print(f"{when} · {entry['title']}\n{entry['detail']}\n")
            if not rows:
                print('No manual memory receipts yet.')
            return 0
        if argv==['list']:
            rows=operations()
            for row in rows:
                print(f"{row['label']} · {row['state']} · {row['detail']} · memory-cancel {row['id']}")
            if not rows:
                print('No panel or shortcut action is running.')
            return 0
        if len(argv)==2 and argv[0]=='stop':
            print(cancel(argv[1]))
            return 0
        if len(argv)==2 and argv[0]=='worker':
            return worker(argv[1])
        if argv and argv[0]=='terminal':
            items=[a for a in argv[1:] if a not in ('--no-color','--oneline','--report')]
            if items[:1] == ['recompress-run'] and len(items) in (4, 5):
                argument = items[1:]
            elif 1 <= len(items) <= 2:
                argument = items[1] if len(items) == 2 else None
            else:
                raise ValueError('Expected one memory action and an optional page age')
            fmt=next((a for a in reversed(argv) if a in ('--oneline','--report')),None)
            oneline=fmt=='--oneline' or (fmt is None and not sys.stdout.isatty())
            color=sys.stdout.isatty() and '--no-color' not in argv and not os.environ.get('NO_COLOR') and os.environ.get('TERM')!='dumb'
            print(begin(items[0],argument,True,oneline,color))
            return 0
        message=''
        if argv==['status']:
            pass
        elif len(argv)==2 and argv[0]=='set-policy':
            message=pref.save_automatic(json.loads(argv[1]),pref.native_active())
        elif len(argv)==3 and argv[0]=='set':
            pref.change(argv[1],argv[2],pref.native_active())
            message='Saved'
        elif argv and argv[0]=='run' and len(argv) in (2,3):
            message=begin(argv[1],argv[2] if len(argv)==3 else None)
        elif len(argv)==2 and argv[0]=='cancel':
            message=cancel(argv[1])
        else:
            raise ValueError('Expected status, set KEY VALUE, run ACTION or cancel ID')
        data=status()
        if message:
            data['message']=message
        print(json.dumps(data))
        return 0
    except (ValueError,KeyError,OSError,subprocess.SubprocessError) as exc:
        print(json.dumps(dict(ok=False,message=str(exc),error=str(exc))))
        return 1

if __name__=='__main__':
    sys.exit(main(sys.argv[1:]))
