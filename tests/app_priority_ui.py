#!/usr/bin/env python3
"""Exercise the real app picker and selection request on a private Qt display."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
from private_quickshell import private_shell

REPO = Path(__file__).resolve().parents[1]
SOURCE = Path(os.environ.get('POLICY_QML_SOURCE', REPO/'dots/.config/quickshell/ii'))
SCRIPT = '''from pathlib import Path
import importlib.util,json,os,sys,time
home=Path.home()
sys.path.insert(0,str(Path(__file__).resolve().parent))
import focus_panel
focus_panel.FOCUS=home/'focus.json'
spec=importlib.util.spec_from_file_location('priority_under_test',Path(__file__).with_name('priority-under-test.py'))
backend=importlib.util.module_from_spec(spec);spec.loader.exec_module(backend)
backend.ROOT=home;backend.NATIVE=home
def cpu():
 state=json.loads((home/'status.json').read_bytes())['native']['focus_performance']
 return dict(scope=state['scope'],pid=state['pid'],generation=state['daemon_generation'],weight='10000',clamp='max') if state['leased'] else {}
backend.cpu_readback=cpu
action=json.loads(sys.stdin.readline())
with (home/'calls').open('a') as f:print(action['action'],file=f)
if action['action']=='snapshot':
 (home/'full-read-started').touch();end=time.monotonic()+15
 while not (home/'pin-made').exists() and time.monotonic()<end:time.sleep(.03)
 (home/'full-read-ended').touch()
 print(json.dumps(dict(backend.priority_snapshot(),devices=[],leases={},rules=[],graphics={})))
else:
 try:print(json.dumps(backend.main(action)))
 except (OSError,ValueError,KeyError,subprocess.SubprocessError) as error:print(json.dumps(dict(error=str(error))));sys.exit(1)
'''
CHANGE = '''#!/usr/bin/python3
from pathlib import Path
import json,os,sys
h=Path.home();sys.path.insert(0,str(h/'scripts'))
import focus_panel
def atomic(path,v):
 tmp=path.with_suffix('.writing');tmp.write_text(json.dumps(v));os.replace(tmp,path)
def state():return json.loads((h/'status.json').read_bytes())['native']['focus_performance']
assert sys.argv[1]=='panel'
req=json.loads(sys.argv[2]);focus_panel.FOCUS=h/'focus.json'
focus_panel.apply(h,os.getuid(),req,state)
rec=state()
if req['action']=='pin-app':
 pid=req['window']['pid'];rec.update(active=True,leased=True,pid=pid,scope='/test/'+str(pid),reason='selected-window-cpu-boost')
 with (h/'pins').open('a') as log:print(pid,file=log)
 if (h/'full-read-started').is_file() and not (h/'full-read-ended').exists():(h/'independent').touch()
 (h/'pin-made').touch()
else:rec.update(active=False,leased=False,pid=0,scope='',reason='no-isolated-focused-workload')
import time
atomic(h/'status.json',dict(timestamp=int(time.time()),native=dict(focus_performance=rec)))
'''


def run():
    with tempfile.TemporaryDirectory(prefix='qs-priority-ui-') as temp:
        root=Path(temp);home=root/'home';home.mkdir(mode=0o700)
        shell=root/'config/quickshell/ii';shutil.copytree(SOURCE,shell)
        profile=root/'config/illogical-impulse/config.json';profile.parent.mkdir();profile.write_text('{}')
        direct=shell/'modules/common/Directories.qml';direct.write_text(direct.read_text().split('    // Cleanup on init')[0]+'}\n')
        focus=shell/'services/FocusMode.qml'
        focus.write_text(focus.read_text().replace('"/run/cryod"',json.dumps(str(home))).replace('"/run/focus-mode"',json.dumps(str(home))).replace('"/var/lib/cryod-desktop"',json.dumps(str(home))))
        helper=shell/'scripts/performance-panel.py';helper.rename(helper.with_name('priority-under-test.py'));helper.write_text(SCRIPT)
        (home/'scripts').symlink_to(shell/'scripts',target_is_directory=True)
        change=home/'.local/bin/focus-mode.sh';change.parent.mkdir(parents=True);change.write_text(CHANGE);change.chmod(0o700)
        uid=os.getuid();(home/f'enabled-{uid}').write_text('1\n')
        def atomic(name,v):
            path=home/name;tmp=path.with_suffix('.new');tmp.write_text(json.dumps(v));os.replace(tmp,path)
        state=dict(schema=1,uid=uid,daemon_generation=19,enabled=True,available=True,active=False,leased=False,pid=0,
                   scope='',reason='no-isolated-focused-workload',window_target_version=1,app_target_version=1)
        def status(**fields):
            file=home/'status.json'
            current=json.loads(file.read_bytes())['native']['focus_performance'] if file.is_file() else state.copy()
            atomic('status.json',dict(timestamp=int(time.time()),native=dict(focus_performance=current|fields)))
        def window(pid,focused=True,visible=True,slot=1):
            ticks=int((Path('/proc')/str(pid)/'stat').read_text().rsplit(')',1)[1].split()[19])
            return dict(pid=pid,uid=uid,start_ticks=ticks,app_id='osu!',window_slot=slot,first_sequence=slot,
                        workspace=2,workspace_known=True,focused=focused,visible=visible,instance='fixture-'+str(pid))
        def feed(windows,epoch=9,ms=15000):
            now=int(time.clock_gettime(time.CLOCK_BOOTTIME)*1000)
            atomic('focus.json',dict(uid=uid,enabled=True,fresh=True,daemon_generation=19,epoch=epoch,windows=windows,
                received_boottime_ms=now,valid_until_boottime_ms=now+ms))
        feed([]);status()
        entry=shell/'priority-trial.qml';shutil.copy2(REPO/'tests/fixtures/app-priority.qml',entry)
        launch,env=private_shell(root,home,entry);log=root/'ui.log'
        children=[];seen=set();first=second=None;proc=None
        def spawn():
            target=subprocess.Popen(['/usr/bin/sleep','60'],stdin=subprocess.DEVNULL);children.append(target);return target
        try:
            with log.open('w') as out:
                proc=subprocess.Popen(launch,env=env,stdout=out,stderr=subprocess.STDOUT)
                end=time.monotonic()+35
                while proc.poll() is None and time.monotonic()<end:
                    text=log.read_text()
                    for step in ('LAUNCH','HIDE','WITHDRAW','RECREATE','EXIT','SHORT_LEASE','RECOVER','CLOSED'):
                        if step in seen or 'TRIAL_'+step not in text:continue
                        seen.add(step)
                        if step=='LAUNCH':
                            first=spawn();feed([window(first.pid)])
                        elif step=='HIDE':feed([window(first.pid,False,False)])
                        elif step=='WITHDRAW':
                            feed([]);status(active=False,leased=False,reason='selected-window-gone',pid=0,scope='')
                        elif step=='RECREATE':
                            feed([window(first.pid,False,True,slot=41)],epoch=10);status(active=True,leased=True,pid=first.pid,scope='/test/'+str(first.pid),reason='selected-window-cpu-boost')
                        elif step=='EXIT':
                            first.terminate();first.wait(3);second=spawn();feed([window(second.pid)],epoch=11)
                            status(active=False,leased=False,reason='selected-window-gone',pid=0,scope='')
                        elif step=='SHORT_LEASE':feed([window(second.pid)],epoch=12,ms=450)
                        elif step=='RECOVER':feed([window(second.pid)],epoch=12)
                        elif step=='CLOSED':feed([],epoch=13)
                    if 'PRIORITY_PASS' in text or 'PRIORITY_FAIL' in text or 'Failed to load configuration' in text:break
                    time.sleep(.035)
                assert 'PRIORITY_PASS' in log.read_text(),log.read_text()[-1800:]
                assert first and second and (home/'pins').read_text().splitlines()==[str(first.pid),str(second.pid)]
                assert (home/'independent').is_file() and not (home/f'target-{uid}.json').exists()
                reads=(home/'calls').read_text().splitlines().count('priority')
                feed([],epoch=14);time.sleep(.25)
                assert reads==(home/'calls').read_text().splitlines().count('priority')
        finally:
            if proc is not None and proc.poll() is None:proc.terminate();proc.wait(timeout=8)
            for child in children:
                if child.poll() is None:child.terminate()
                child.wait(timeout=3)
        return dict(states=sorted(seen),pinActions=2,readDuringFullSnapshot=True,closedPageQuiet=True,priorityReads=reads)


if __name__=='__main__':print(json.dumps(run()))
