#!/usr/bin/env python3
"""Click production tiles, dialogs and controls on Qt's private offscreen display."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

from private_quickshell import private_shell

REPO = Path(__file__).resolve().parents[1]


def helper(path, body):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text('#!/usr/bin/python3\nimport json,sys,time,os\nfrom pathlib import Path\nhome=Path.home()\n'+body)
    path.chmod(0o755)


parser = argparse.ArgumentParser()
parser.add_argument('--legacy-focus', action='store_true', help='Exercise the legacy focus protocol without pinning')
parser.add_argument('--window-only', action='store_true', help='Use the window pin protocol without app-instance pins')
parser.add_argument('--legacy-helper', action='store_true', help='Exercise readback-only hardware discovery')
args = parser.parse_args()
legacy = args.legacy_focus

with tempfile.TemporaryDirectory(prefix='qs-policy-ui-') as name:
    root = Path(name)
    home = root/'home'
    for d in (home, root/'runtime',root/'config',root/'cache',root/'state',root/'data'):
        d.mkdir(mode=0o700)
    profile=root/'config/illogical-impulse/config.json'
    profile.parent.mkdir()
    profile.write_text('{}')
    shell = root/'config/quickshell/ii'
    source = Path(os.environ.get('POLICY_QML_SOURCE', REPO/'dots/.config/quickshell/ii'))
    shutil.copytree(source,shell)
    direct = shell/'modules/common/Directories.qml'
    direct.write_text(direct.read_text().split('    // Cleanup on init')[0]+'}\n')
    state = dict(schema=1, uid=os.getuid(), enabled=False,available=True,active=False,leased=False,
                 reason='off')
    if not legacy:
        state.update(window_target_version=1, daemon_generation=1)
        if not args.window_only:
            state["app_target_version"] = 1
    (home/'governor').write_text('schedutil')
    (home/'status.json').write_text(json.dumps(dict(timestamp=int(time.time()), native={'focus_performance':state})))
    focus = shell/'services/FocusMode.qml'
    for target in ('/run/cryod','/run/focus-mode','/var/lib/cryod-desktop'):
        focus.write_text(focus.read_text().replace('"'+target+'"',json.dumps(str(home))))
    helper(home/'.local/bin/focus-mode.sh', '''
with (home/'actions').open('a') as f: print(sys.argv[1],file=f)
p=home/'status.json';d=json.loads(p.read_text());d['timestamp']=int(time.time())
d['native']['focus_performance']['enabled']=sys.argv[1]=='on'
t=home/'new';t.write_text(json.dumps(d));t.replace(p)
''')
    helper(shell/'scripts/performance-panel.py', '''
a=json.loads(sys.stdin.readline()); op=a['action'];state=home/'pin'
def row(app,pid,focused):
 w=dict(pid=pid,birth="213",slot=pid+100,app=app,generation=1,epoch="1",first="1")
 if os.environ.get("WIDGET_WINDOW_ONLY") != "1": w["instance"]="fixture-"+str(pid)
 return dict(key=app,window=w,focused=focused,label=f"{app.title()} · PID {pid}")
rules=home/'rules';leases=home/'leases'
stored=json.loads(rules.read_text()) if rules.exists() else []
held=json.loads(leases.read_text()) if leases.exists() else {}
device=dict(kind='cpu',id='cpu:fixture',label='CPU policy 0',driver='acpi-cpufreq',cpus='0',domain='0 6',minimum='1550000',maximum='3400000',
            current=(home/'governor').read_text(),governorPath=str(home/'governor'),choices=['schedutil','performance','powersave'],epp=False)
devices=[dict(device,id='cpu:'+str(i),label='CPU policy '+str(i)) for i in reversed(range(1,35))]+[device]
if op in ('snapshot','priority'): d=dict(graphics=dict(requested=True,verified=False,leased=True,gpuMode='high',latencyOwner='external',latencyActive='active'),hardwarePanel=os.environ.get('WIDGET_TEST_READONLY') != '1',devices=devices,leases=held,revision=str(len(stored)),adopted=True,windows=[row('editor',22,True),row('game',21,False)],target=json.loads(state.read_text()) if state.exists() else None,rules=stored,errors=[])
elif op=='cpu-draft':
 assert a['command']=='read'
 d=dict(available=False)
elif op=='inspect': d=dict(identity=dict(grouping="isolated-scope",application_selector=dict(app_id='private.editor.desktop')),consent={},assessment={})
elif op=='inspect-installed':
 assert a['manifest']['command']==['/bin/true']
 d=dict(selector=dict(kind='installed-application',app_id='private.music.desktop'))
elif op=='follow':
 state.unlink();d={}
 with (home/'actions').open('a') as f:print('follow',file=f)
elif op in ('pin','pin-app'):
 assert (op=='pin') == (os.environ.get('WIDGET_WINDOW_ONLY')=='1')
 state.write_text(json.dumps(a['window']));d=dict(message='Pinned')
 with (home/'actions').open('a') as f:print('pin',a['window']['app'],file=f)
elif op=='rule':
 rules.write_text(json.dumps([dict(id='r',label='editor',selector=a['selector'],category=a['category'],override=a['override'])]))
 with (home/'actions').open('a') as f:print('classify',a['selector']['app_id'],a['category'],file=f)
 d=dict(message='Rule saved')
elif op=='hardware':
 (home/'governor').write_text(a['value'])
 leases.write_text(json.dumps({a['id']:dict(after=a['value'])}))
 with (home/'actions').open('a') as f:print('hardware',a['id'],a['value'],file=f)
 d=dict(message='Applied')
else: raise ValueError(op)
status=home/'status.json';raw=json.loads(status.read_text());raw['timestamp']=int(time.time())
if op in ('snapshot','priority'):
 d.update(windowState='current',validForMs=15000,targetState='matched' if d['target'] else 'follow')
 if d['target'] and raw['native']['focus_performance'].get('reason')=='selected-window-gone':
  d['windows']=[r for r in d['windows'] if r['window']['app']!=d['target']['app']]
  d['targetState']='ended'
cpu=raw['native']['focus_performance']
if op in ('pin','pin-app'):
 cpu.update(active=True,leased=True,pid=a['window']['pid'],reason='selected-window-cpu-boost')
elif op=='follow':
 cpu.update(active=False,leased=False,pid=0,reason='no-isolated-focused-workload')
if op not in ('snapshot','priority','inspect','inspect-installed','cpu-draft'):
 temp=home/'newstatus';temp.write_text(json.dumps(raw));temp.replace(status)
print(json.dumps(d))
''')
    helper(home/'.local/bin/build-quota', '''
a=sys.argv[1:]
if a[0]=='status': d=dict(enabled=True,strategy='adaptive',policy=dict(physical_cores=6,reserve_cores=3),kernel={})
elif a[0]=='jobs':
 if a == ['jobs','--sort','ram','--json']: (home/'sorted-by-ram').touch()
 assert '--json' in a
 jobs=[] if (home/'empty').exists() else [dict(id='p:42:123',pid=42,name='Private compile',project='Test & <Release>',
     usage=dict(source='cgroup',cpu_seconds=75,elapsed_seconds=300,memory_bytes=1572864,memory_peak_bytes=2097152,
                swap_bytes=0,io_read_bytes=None,io_write_bytes=4096),allowed_cpus=[0],owned_stops=0,pending_stops=0,external_stops=0)]
 d=dict(jobs=jobs,default_cpu=12 if not jobs else None)
elif a[:2]==['queue','list']: d=dict(enabled=False,total=1,continuations=[],jobs=[dict(id='1'*32,name='Finished fixture',phase='succeeded',execution_started=True)])
elif a[:2]==['queue','result']: d=dict(id='1'*32,phase='succeeded')
elif a==['boost','p:42:123']:
 with (home/'actions').open('a') as f:print(*a,file=f)
 print('PID       BUILD / PROJECT       CPU USED     AGE');sys.exit(0)
elif a==['limit','all','12']:
 (home/'empty').touch()
 with (home/'actions').open('a') as f:print(*a,file=f)
 print('PID       BUILD / PROJECT       CPU USED     AGE')
 print('No current builds discovered.');sys.exit(0)
else: raise ValueError(a)
print(json.dumps(d))
''')
    desktop = root/'data/applications/private.music.desktop'
    desktop.parent.mkdir()
    desktop.write_text('[Desktop Entry]\nType=Application\nName=Private Music Fixture\nExec=/bin/true\n')
    fixture = shell/'policy-test.qml'
    shutil.copy2(REPO/'tests/fixtures/policy-panels.qml',fixture)
    launch, env = private_shell(root, home, fixture)
    if args.window_only:
        env['WIDGET_WINDOW_ONLY'] = '1'
    if args.legacy_helper:
        env['WIDGET_TEST_READONLY'] = '1'
    if legacy:
        env['WIDGET_TEST_LEGACY'] = '1'
    log = root/'log'
    with log.open('w') as out:
        proc = subprocess.Popen(launch,env=env,stdout=out,stderr=subprocess.STDOUT,start_new_session=True)
    try:
        deadline = time.monotonic()+55
        changed_governor = False
        refreshed_open_list = False
        exited_pin = False
        while proc.poll() is None and time.monotonic()<deadline:
            text=log.read_text()
            if not exited_pin and 'VERIFY_EXITED_PIN' in text:
                path = home/'status.json'
                snapshot = json.loads(path.read_text())
                snapshot['timestamp'] = int(time.time())
                snapshot['native']['focus_performance'].update(active=False, leased=False, pid=0, reason='selected-window-gone')
                temporary = home/'exited-status'
                temporary.write_text(json.dumps(snapshot))
                temporary.replace(path)
                exited_pin = True
            if not changed_governor and 'VERIFY_EXTERNAL_GOVERNOR' in text:
                (home/'governor').write_text('powersave')
                changed_governor = True
            if not refreshed_open_list and 'VERIFY_OPEN_REFRESH' in text:
                path = home/'status.json'
                snapshot = json.loads(path.read_text())
                snapshot['timestamp'] = int(time.time())
                state = snapshot['native']['focus_performance']
                state.update(fixturePulse=True, reason='no-isolated-focused-workload')
                if not legacy:
                    state['scope_detail'] = 'multiple-process-trees'
                temporary = home/'fresh-status'
                temporary.write_text(json.dumps(snapshot))
                temporary.replace(path)
                refreshed_open_list = True
            if any(s in text for s in ('POLICY_UI_PASS','POLICY_FAIL','Failed to load configuration')):
                break
            time.sleep(.1)
        text=log.read_text()
        assert 'POLICY_UI_PASS' in text, text[-7000:]
        expected = ['on','classify private.editor.desktop game','classify private.music.desktop unknown','boost p:42:123','limit all 12']
        if not args.legacy_helper:
            expected.insert(3,'hardware cpu:fixture performance')
        if not legacy:
            expected[1:1] = ['pin game','follow','pin editor']
        assert (home/'actions').read_text().splitlines() == expected
        assert (home/'sorted-by-ram').is_file()
        print('Legacy focus capability gating' if legacy else 'Window-target protocol v1')
        print('PASS private Qt pointer/keyboard interactions, tiles, classification, hardware, targeted boost, queue result, settings search and watcher release')
    finally:
        if proc.poll() is None:
            import signal
            os.killpg(proc.pid,signal.SIGTERM)
            proc.wait(timeout=6)
