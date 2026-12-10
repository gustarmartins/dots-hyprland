#!/usr/bin/env python3
"""Exercise widget requests against disposable policy, process and sysfs state."""
import contextlib
import importlib.util
import io
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[1]/'dots/.config/quickshell/ii/scripts'
sys.path.insert(0, str(SCRIPTS))
import focus_panel as hw


def module(name, path):
    spec = importlib.util.spec_from_file_location(name,path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


performance = module('performance_panel',SCRIPTS/'performance-panel.py')
build = module('build_panel',SCRIPTS/'build-quota-panel.py')


class PanelTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.uid = os.getuid()

    def test_graphics_uses_the_authenticated_owner_for_saved_and_effective_state(self):
        effects = dict(leased=True, gpuMode='high', latencyOwner='external', latencyActive='active')
        data = dict(scope='performance-graphics', saved=dict(hardware=True), observed=dict(hardware=False), graphics=effects)
        result = subprocess.CompletedProcess([], 0, json.dumps(data), '')
        with patch.object(subprocess, 'run', return_value=result) as read:
            state = performance.graphics_readback()
        self.assertTrue(state['requested'])
        self.assertFalse(state['verified'])
        self.assertEqual(state['latencyOwner'], 'external')
        self.assertEqual(json.loads(read.call_args.args[0][-1]), dict(action='graphics-profile', args=[]))
        with patch.object(subprocess, 'run', return_value=subprocess.CompletedProcess([], 1, '', 'owner busy')):
            with self.assertRaisesRegex(ValueError, 'owner busy'):
                performance.graphics_readback()

    def test_hardware_apply_restore_and_independent_changes(self):
        cpu, drm = self.root/'cpu',self.root/'drm'
        policy, gpu = cpu/'policy0',drm/'card1/device'
        policy.mkdir(parents=True)
        gpu.mkdir(parents=True)
        for name, value in dict(scaling_governor='schedutil',scaling_driver='acpi-cpufreq',
                                scaling_available_governors='performance schedutil powersave userspace',
                                related_cpus='0',freqdomain_cpus='0 6',scaling_min_freq='1550000',scaling_max_freq='3400000').items():
            (policy/name).write_text(value)
        (gpu/'vendor').write_text('0x1002')
        profile = gpu/'pp_power_profile_mode'
        def profiles(index):
            return '\n'.join(f'{i} {name}{"*" if i==index else ""}:' for i,name in enumerate(['BOOTUP_DEFAULT','3D_FULL_SCREEN','CUSTOM']))
        profile.write_text(profiles(0))
        mode = gpu/'power_dpm_force_performance_level'
        mode.write_text('auto')
        self.enterContext(patch.multiple(hw,CPU=cpu,DRM=drm))
        (self.root/f'enabled-{self.uid}').write_text('1\n')
        def apply(**fields):
            return hw.apply(self.root,self.uid,fields,lambda:dict(enabled=True))
        real_write = hw.write
        def write(path, value, getter=None):
            if path.name == 'pp_power_profile_mode':
                profile.write_text(profiles(int(value)))
                self.assertEqual(getter(),value)
            else:
                real_write(path,value,getter)
        self.enterContext(patch.object(hw,'write',write))
        (cpu/'boost').write_text('1')
        settings = {r['kind']:r for _,r in hw.hardware()}
        apply(action='hardware',id=settings['boost']['id'],before='1',value='0')
        self.assertEqual(hw.read(cpu/'boost'),'0')
        apply(action='restore',id=settings['boost']['id'])
        self.assertEqual(hw.read(cpu/'boost'),'1')
        cpu_id, gpu_id = settings['cpu']['id'],settings['gpu']['id']
        governor = dict(action='hardware',id=cpu_id,before='schedutil',value='performance')
        graphics = dict(action='hardware',id=gpu_id,before='0',value='1',dpm='auto')
        apply(**governor)
        self.assertEqual(hw.read(policy/'scaling_governor'),'performance')
        apply(action='restore',id=cpu_id)
        self.assertEqual(hw.read(policy/'scaling_governor'),'schedutil')
        apply(**governor)
        (policy/'scaling_governor').write_text('powersave')
        apply(**graphics)
        self.assertEqual((hw.read(mode),hw.profile_value(gpu)),('manual','1'))
        hw.retire(self.root,self.uid)
        self.assertEqual((hw.read(mode),hw.profile_value(gpu)),('auto','0'))
        self.assertEqual(hw.read(policy/'scaling_governor'),'powersave')
        self.assertEqual(hw.leases(self.root,self.uid),{})
        with self.assertRaises(ValueError):
            apply(**governor)
        def failed_write(path, value, getter=None):
            if path.name == 'pp_power_profile_mode':
                raise OSError('fixture refused profile')
            real_write(path,value,getter)
        with patch.object(hw,'write',failed_write), self.assertRaises(OSError):
            apply(**graphics)
        self.assertEqual(hw.read(mode),'auto')
        self.assertEqual(hw.leases(self.root,self.uid),{})
        apply(**graphics)
        mode.write_text('low')
        hw.retire(self.root,self.uid)
        self.assertEqual(hw.read(mode),'low')
        mode.write_text('auto')
        profile.write_text(profiles(0))
        (self.root/f'hardware-{self.uid}.json').write_text('{}')
        with self.assertRaises(ValueError):
            apply(**graphics)
        self.assertEqual(hw.read(mode),'auto')

    def test_window_pin_exit_and_generation(self):
        pid = os.getpid()
        born = Path('/proc/self/stat').read_text().rsplit(')',1)[1].split()[19]
        now = int(time.clock_gettime(time.CLOCK_BOOTTIME)*1000)
        focus = dict(uid=self.uid, fresh=True, daemon_generation=88,epoch=5,received_boottime_ms=now,
                     valid_until_boottime_ms=now+15000,windows=[dict(uid=self.uid,pid=pid,start_ticks=int(born),
                     focused=True,first_sequence=8,window_slot=2,app_id='private-app',workspace=2)])
        feed = self.root/'focus.json'
        feed.write_text(json.dumps(focus))
        self.enterContext(patch.object(hw,'FOCUS',feed))
        (self.root/f'enabled-{self.uid}').touch()
        state = lambda: dict(window_target_version=1,enabled=True,daemon_generation=88)
        w = performance.windows()[0]['window']
        performance.check_window(w)
        hw.apply(self.root,self.uid,dict(action='pin',window=w),state)
        with self.assertRaisesRegex(ValueError, 'window-target'):
            hw.apply(self.root,self.uid,dict(action='pin',window=w),lambda:dict(enabled=True))
        target = self.root/f'target-{self.uid}.json'
        self.assertEqual(json.loads(target.read_text())['slot'],2)
        for field, value in [('generation',89),('slot',3),('birth','1'),('epoch','6'),('first','9')]:
            with self.assertRaises(ValueError):
                hw.apply(self.root,self.uid,dict(action='pin',window=dict(w,**{field:value})),state)
        # A picker can stay open across roster resyncs. Only a verified app
        # instance survives that renumbering; a different executable cannot.
        state = lambda: dict(window_target_version=1, app_target_version=1, enabled=True, daemon_generation=88)
        focus['windows'][0]['instance'] = '1:2:3:4'
        feed.write_text(json.dumps(focus))
        app = performance.windows()[0]['window']
        focus.update(epoch=9)
        focus['windows'][0].update(first_sequence=3540, window_slot=14)
        feed.write_text(json.dumps(focus))
        performance.check_window(app, executable=False)
        hw.apply(self.root,self.uid,dict(action='pin-app',window=app),state)
        saved = json.loads(target.read_bytes())
        self.assertEqual(saved['instance'], app['instance'])
        self.assertNotIn('slot', saved)
        focus['windows'][0]['instance'] = '1:5:3:4'
        feed.write_text(json.dumps(focus))
        with self.assertRaisesRegex(ValueError, 'window list changed'):
            performance.check_window(app)
        with self.assertRaises(ValueError):
            hw.apply(self.root,self.uid,dict(action='pin-app',window=app),state)
        self.assertEqual(saved, json.loads(target.read_bytes()))
        focus['fresh'] = False
        feed.write_text(json.dumps(focus))
        with self.assertRaisesRegex(ValueError, 'Waiting for a current window list'):
            performance.check_window(app, executable=False)
        focus['fresh'] = True
        focus['windows'] = []
        feed.write_text(json.dumps(focus))
        with self.assertRaises(ValueError):
            performance.check_window(w)
        with self.assertRaises(ValueError):
            hw.apply(self.root,self.uid,dict(action='pin',window=w),state)
        hw.apply(self.root,self.uid,dict(action='follow'),state)
        self.assertFalse(target.exists())

    def test_priority_readback_distinguishes_closed_withdrawn_and_unavailable(self):
        child = subprocess.Popen(['/usr/bin/sleep', '30'])
        def retire():
            if child.poll() is None:
                child.terminate()
                child.wait(3)
        self.addCleanup(retire)
        birth = (Path('/proc')/str(child.pid)/'stat').read_text().rsplit(')', 1)[1].split()[19]
        uid = os.getuid()
        now = int(time.clock_gettime(time.CLOCK_BOOTTIME)*1000)
        feed = self.root/'focus.json'
        record = dict(uid=uid, enabled=True, fresh=True, daemon_generation=18, epoch=5, received_boottime_ms=now,
                      valid_until_boottime_ms=now+15000, windows=[])
        self.enterContext(patch.object(hw, 'FOCUS', feed))
        self.enterContext(patch.object(performance, 'ROOT', self.root))
        self.enterContext(patch.object(performance, 'cpu_readback', return_value={}))
        self.enterContext(patch.object(performance, 'graphics_readback', side_effect=AssertionError('Unrelated snapshot')))
        target = self.root/f'target-{uid}.json'
        pin = dict(pid=child.pid, app='osu!', birth=int(birth), generation=18, instance='fixture')
        def read():
            feed.write_text(json.dumps(record))
            return performance.main(dict(action='priority'))
        self.assertEqual(read()['targetState'], 'follow')
        target.write_text(json.dumps(pin))
        self.assertEqual(read()['targetState'], 'waiting-window')
        entry = dict(pid=child.pid, uid=uid, app_id='osu!', start_ticks=int(birth), window_slot=1, first_sequence=3,
                     instance='fixture', focused=False, visible=False, workspace=1, workspace_known=True)
        record['windows'] = [entry, dict(entry, window_slot=2, first_sequence=8, visible=True)]
        current = read()
        self.assertEqual(current['targetState'], 'matched')
        self.assertEqual(len(current['windows']), 1)
        self.assertTrue(current['windows'][0]['visible'])
        self.assertEqual(current['windows'][0]['count'], 2)
        record['windows'] = [dict(entry, instance='other')]
        self.assertEqual(read()['targetState'], 'changed')
        record['windows'] = []
        record['fresh'] = False
        self.assertEqual(read()['windowState'], 'stale')
        self.assertEqual(read()['targetState'], 'waiting-inventory')
        record['fresh'] = True
        record['daemon_generation'] = 19
        self.assertEqual(read()['targetState'], 'previous-daemon')
        record['daemon_generation'] = 18
        child.terminate();child.wait(3)
        self.assertEqual(read()['targetState'], 'ended')
        feed.unlink()
        unavailable = performance.main(dict(action='priority'))
        self.assertEqual(unavailable['windowState'], 'unavailable')
        self.assertTrue(unavailable['errors'])
        target.write_text('{')
        self.assertEqual(read()['targetState'], 'unavailable')

    def test_classification_native_storage(self):
        binary = os.environ.get('CRYOD_HEAVY_STORE_FIXTURE')
        if not binary:
            self.skipTest('set CRYOD_HEAVY_STORE_FIXTURE to the native storage test binary')
        path, state = self.root/'heavy.json', self.root/'state'
        state.mkdir(mode=0o700)
        def request(command, **fields):
            proc = subprocess.run([binary,str(path),str(state),str(self.uid)],input=json.dumps(dict(command=command,**fields)),
                                  text=True, capture_output=True,check=True)
            return json.loads(proc.stdout)
        path.write_text(json.dumps(request('template')))
        def control(scope,command,**fields):
            self.assertEqual(scope,'heavy-policy')
            r = request(command,version=1,scope=scope,**fields)
            if command=='snapshot':
                return dict(saved=r['document'],saved_revision=r['revision'],boot_id=r['boot_id'],
                            boottime_ms=int(time.clock_gettime(time.CLOCK_BOOTTIME)*1000))
            if not r['ok']:
                raise ValueError(r['reason'])
            return r
        selector=dict(kind='installed-application',uid=self.uid,app_id='test.desktop',
                      definition_sha256='b'*64,manifest_sha256='a'*64)
        self.enterContext(patch.object(performance,'control',control))
        self.enterContext(patch.object(performance,'inspect',return_value=dict(identity=dict(application_selector=selector))))
        original = json.loads(path.read_text())
        revision = lambda: control('heavy-policy','snapshot')['saved_revision']
        creation=dict(action='rule',window={},selector=selector,category='game',override='auto',revision=revision())
        performance.main(creation)
        with self.assertRaises(ValueError):
            performance.main(creation)
        saved=json.loads(path.read_text())['rules'][0]
        self.assertEqual(saved['selector'],selector)
        performance.main(dict(action='rule',id=saved['id'],category='social',override='never',revision=revision()))
        self.assertEqual(json.loads(path.read_text())['rules'][0]['override'],'never')
        performance.main(dict(action='remove',id=saved['id'],revision=revision()))
        self.assertEqual(json.loads(path.read_text()),original)

    def test_installed_rule_verifies_entry_again_before_commit(self):
        descriptor = dict(version=1, app_id='player', working_directory='', command=['/bin/true'], actions={})
        selector = dict(kind='installed-application', uid=self.uid, app_id='player.desktop',
                        definition_sha256='a'*64, manifest_sha256='b'*64)
        snapshot = dict(saved={'rules':[]}, saved_revision='r', boot_id='boot', boottime_ms='1000')
        calls = []
        def control(scope, command, **fields):
            calls.append(command)
            if command == 'snapshot':
                return snapshot
            if command == 'prepare':
                self.assertEqual(fields['changes']['rule']['selector'],selector)
                return dict(state='prepared')
            return dict(state='saved', saved_revision='s', adopted=dict(known=True,revision='s'))
        with patch.object(performance,'control',control), patch.object(performance,'installed_selector',return_value=selector) as verify:
            request = dict(action='rule',manifest=descriptor,selector=selector,revision='r',category='game',override='auto')
            self.assertEqual(performance.main(request)['message'], 'Rule adopted by CryoD')
            self.assertEqual(calls, ['snapshot','prepare','commit'])
            self.assertEqual(verify.call_count,2)
            verify.side_effect = [selector, dict(selector, definition_sha256='c'*64)]
            calls.clear()
            with self.assertRaisesRegex(ValueError, 'changed'):
                performance.main(request)
            self.assertEqual(calls, ['snapshot','prepare','cancel'])

    def test_job_result_keeps_terminal_output_out_of_the_panel(self):
        raw = 'PID       BUILD / PROJECT       CPU USED       AGE'
        jobs = [
            dict(id=f'p:{n}:123', pid=n, name='Compiler', project=f'Project {n}', allowed_cpus=[0,1],
                 usage=dict(cpu_seconds=75,elapsed_seconds=120,memory_bytes=0,memory_peak_bytes=None,
                            swap_bytes=1048576,io_read_bytes=None,io_write_bytes=512,source='live-processes'))
            for n in range(40,45)]
        calls = []
        def private_call(*argv, structured=False):
            calls.append((argv,structured))
            return dict(jobs=jobs,default_cpu=2,pause_future=False) if structured else raw

        with patch.object(build,'call',private_call):
            report = build.main(dict(action='limit',target='all',cpus=2,sort='ram'))
            self.assertEqual(calls, [(('limit','all','2'),False),(('jobs','--sort','ram'),True)])
            self.assertEqual(len(report['report']['jobs']),5)
            self.assertNotIn(raw,report['message'])
            self.assertIn('2 more builds',report['message'])
            first = report['report']['jobs'][0]
            self.assertEqual(report['detail']['jobs'][0]['display'], first)
            facts = dict(first['facts'])
            self.assertEqual(facts['CPU IDs'], '0, 1')
            self.assertEqual(facts['CPU policy'], 'Follow the active policy')
            self.assertEqual((facts['RAM now'],facts['Peak RAM'],facts['Swap']), ('0 B','Unavailable','1 MiB'))
            self.assertEqual(facts['Total CPU time'],'1 min 15 s')
            self.assertIn('Live processes only',first['note'])
            individual = build.main(dict(action='inherit',target='p:44:123'))
            self.assertEqual([j['id'] for j in individual['report']['jobs']],['p:44:123'])
            jobs.clear()
            empty = build.main(dict(action='limit',target='all',cpus=12))
            self.assertEqual(empty['message'].splitlines(), ['CPU limit saved',
                'Current and new builds can use up to 12 logical CPUs.', 'No active builds found.'])

    def test_job_action_and_readback_fail_independently(self):
        request = dict(action='resume',target='all')
        with patch.object(build,'call',side_effect=ValueError('Action refused')) as cli:
            with self.assertRaisesRegex(ValueError,'Action refused'):
                build.main(request)
            cli.assert_called_once_with('resume','all')
        with patch.object(build,'call',side_effect=['CLI table', ValueError('Readback unavailable')]) as cli:
            reply = build.main(request)
            self.assertEqual(cli.call_count,2)
            self.assertIsNone(reply['detail'])
            self.assertEqual(reply['report']['title'],'Resume requested')
            self.assertIn('Readback unavailable',reply['message'])
            self.assertNotIn('No active builds',reply['message'])

    def test_build_cli_round_trips(self):
        installed = Path(os.environ.get('BUILD_QUOTA_SOURCE',Path.home()/'.local/libexec/build_quota.py'))
        if not installed.is_file():
            self.skipTest('installed build-quota source is required')
        q = module('private_quota',installed.resolve())
        q.STATE = self.root/'state'
        q.POLICY, q.RUNTIME, q.DISABLED = (self.root/name for name in ('policy','runtime','off'))
        q.BOOT_ID = 'fixture-boot'
        # Only this disposable job and journal can participate. No real CPU,
        # systemd, signal or dispatch operation is reachable through the fixture.
        pid=os.getpid()
        birth=Path('/proc/self/stat').read_text().rsplit(')',1)[1].split()[19]
        identity=f'p:{pid}:{birth}'
        job=dict(id=identity,name='test',project='test',pid=pid,start=birth,members=[pid],unit='test.scope',launch=None)
        self.enterContext(patch.multiple(q,configure_slice=lambda *_:None,restore=lambda:None,restrict=lambda *_:None,
            verify_slice=lambda *_:'fixture mask',show=lambda *_:{}, CGROUP_ROOT=self.root,
            ctl=lambda *a,**kw:subprocess.CompletedProcess(a,0,'active\n',''),
            select_cpus=lambda n:([2,3],[0,1],4), same_identity=lambda *a:False))
        c = q.controls()
        self.enterContext(patch.object(c,'jobs',return_value=({pid:dict(start=birth)}, {pid},{identity:job})))
        self.enterContext(patch.object(q.usage(),'sample',return_value=dict(source='cgroup',cpu_seconds=4,elapsed_seconds=8,
            memory_bytes=0,memory_peak_bytes=0,swap_bytes=0,io_read_bytes=0,io_write_bytes=0)))
        self.enterContext(patch.object(q.queue(),'systemctl',return_value=None))
        self.enterContext(patch.object(q.queue(),'unit_info',return_value={}))
        def private_call(*args,structured=False):
            out=io.StringIO()
            with patch.object(sys,'argv',['build-quota',*args]+(['--json'] if structured else [])), contextlib.redirect_stdout(out):
                q.main()
            return json.loads(out.getvalue()) if structured else out.getvalue().strip()
        self.enterContext(patch.object(build,'call',private_call))
        with patch.object(subprocess,'run',side_effect=AssertionError('unexpected external command')):
            send=lambda action,**f: build.main(dict(action=action,**f))
            send('on')
            send('add',app='fixture.game')
            send('fixed',cores=2)
            self.assertEqual(json.loads(q.POLICY.read_text())['strategy'],'fixed')
            send('on')
            self.assertIn('fixture.game',json.loads(q.POLICY.read_text())['focus_apps'])
            send('remove',app='fixture.game')
            send('limit',target=identity,cpus=1)
            self.assertEqual(c.read(q)['jobs'][identity]['cpu'],1)
            for bad in ('','all','42'):
                with self.assertRaises(ValueError):
                    send('boost',target=bad)
            send('boost',target=identity)
            self.assertEqual(c.read(q)['jobs'][identity]['cpu'],'boost')
            send('inherit',target=identity)
            with patch.object(subprocess,'run',return_value=subprocess.CompletedProcess([],0)) as timer:
                send('pause',target='all',duration='3m',future=True)
                delay=next(arg for arg in timer.call_args.args[0] if arg.startswith('--on-active='))
                self.assertAlmostEqual(float(delay[12:-1]),180,delta=2)
            self.assertTrue(c.read(q)['pause_future'])
            send('resume',target='all')
            self.assertFalse(c.read(q)['pause_future'])
            send('verify')
            send('sync')
            send('dispatch-off')
            response=send('enqueue',name='fixture',key='fixture',owner='11111111-1111-4111-8111-111111111111',cwd=str(self.root),command='/bin/echo "two words"')
            jid=response['id']
            self.assertEqual(q.queue().record(q,jid)[0]['argv'],['/bin/echo','two words'])
            follow=send('follow',id=jid,thread='11111111-1111-4111-8111-111111111111',reason='inspect fixture')
            fid=follow['id']
            send('follow-result',id=fid)
            send('follow-cancel',id=fid)
            send('cancel',id=jid)
            self.assertEqual(send('result',id=jid)['phase'],'cancelled')
            with self.assertRaises(ValueError):
                send('cancel',id=jid)
            send('dispatch-on')
            self.assertTrue(q.queue().enabled(q))
            self.assertTrue(json.loads(q.POLICY.read_text())['enabled'])
            self.assertIn("'two words'",send('run',command='echo "two words"')['message'])


if __name__ == '__main__':
    unittest.main()
