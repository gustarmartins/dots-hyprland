#!/usr/bin/env python3
"""Unit tests for dots/.local/bin/recordctl."""
import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
import unittest

REPO = Path(__file__).resolve().parents[1]
RECORDCTL = REPO / 'dots/.local/bin/recordctl'


def load_module():
    loader = importlib.machinery.SourceFileLoader('recordctl_mod', str(RECORDCTL))
    spec = importlib.util.spec_from_loader('recordctl_mod', loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    return mod


class RecordCtlTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.cfg = self.root / 'hypr'
        self.run = self.root / 'run'
        self.ps = self.root / 'power_supply'
        self.ps.mkdir(parents=True)

    def tearDown(self):
        self.tmp.cleanup()

    def call(self, *args):
        env = dict(os.environ)
        env.update({
            'RECORDCTL_CONFIG_DIR': str(self.cfg),
            'RECORDCTL_RUNTIME_DIR': str(self.run),
            'RECORDCTL_POWER_SUPPLY_DIR': str(self.ps),
            'RECORDCTL_NO_NOTIFY': '1',
        })
        res = subprocess.run([str(RECORDCTL), *args], env=env, capture_output=True, text=True, check=True)
        return json.loads(res.stdout)

    def test_default_preset_laptop_vs_desktop(self):
        # Desktop (no battery) -> balanced
        status = self.call('status')
        self.assertEqual(status['preset'], 'balanced')
        self.assertEqual(status['backend'], 'gsr')
        self.assertEqual(status['codec'], 'hevc')

        # Laptop (system battery) -> gaming (lowest FPS impact)
        bat = self.ps / 'BAT1'
        bat.mkdir()
        (bat / 'type').write_text('Battery\n')
        status_lap = self.call('status')
        self.assertEqual(status_lap['preset'], 'gaming')
        self.assertTrue(status_lap['lowPower'])
        self.assertEqual(status_lap['tune'], 'performance')

    def test_presets_and_custom_mutation(self):
        st = self.call('preset', 'quality')
        self.assertEqual(st['preset'], 'quality')
        self.assertEqual(st['codec'], 'hevc_10bit')
        self.assertEqual(st['audioCodec'], 'flac')
        self.assertEqual(st['container'], 'mkv')

        st2 = self.call('set', '--fps', '120', '--audio', 'system_mic', '--low-power', 'on')
        self.assertEqual(st2['preset'], 'custom')
        self.assertEqual(st2['fps'], 120)
        self.assertEqual(st2['audioMode'], 'system_mic')
        self.assertTrue(st2['lowPower'])

    def test_slurp_to_gsr_region_and_command_builder(self):
        mod = load_module()
        self.assertEqual(mod.slurp_to_gsr_region('100,200 1280x720'), '1280x720+100+200')
        self.assertEqual(mod.slurp_to_gsr_region('640x480+10+20'), '640x480+10+20')

        settings = dict(mod.PRESETS['gaming'], audioMode='system_mic', showCursor=True)
        hw = {'hasGsr': True, 'hasKms': True, 'hasWfRecorder': True,
              'vaapiCodecs': ['h264', 'hevc', 'hevc_10bit'], 'renderDevice': '/dev/dri/renderD128'}
        cmd, backend = mod.build_command(settings, Path('/tmp/out.mp4'), 'eDP-1', 60, '10,20 800x600', 'system_mic', hw)
        self.assertEqual(backend, 'gsr')
        self.assertIn('gpu-screen-recorder', cmd[0])
        self.assertIn('region', cmd)
        self.assertIn('800x600+10+20', cmd)
        self.assertIn('default_output|default_input', cmd)
        self.assertIn('-low-power', cmd)
        self.assertEqual(cmd[cmd.index('-low-power') + 1], 'yes')

        # Fallback to wf-recorder VAAPI when backend=wf-vaapi
        settings['backend'] = 'wf-vaapi'
        cmd2, backend2 = mod.build_command(settings, Path('/tmp/out.mp4'), 'DP-1', 144, None, 'system', hw)
        self.assertEqual(backend2, 'wf-vaapi')
        self.assertEqual(cmd2[0], 'wf-recorder')
        self.assertIn('hevc_vaapi', cmd2)
        self.assertIn('/dev/dri/renderD128', cmd2)

    def test_constant_bitrate_uses_kbps_and_retains_the_quality_preset_for_other_modes(self):
        mod = load_module()
        old = mod.normalize_settings(dict(backend='gsr', bitrateMode='cbr', quality='very_high'))
        hw = dict(hasGsr=True, vaapiCodecs=['hevc'])
        def quality(settings):
            cmd, _ = mod.build_command(settings, Path('/tmp/sample.mkv'), 'screen', 60, None, 'none', hw)
            return cmd[cmd.index('-q') + 1]
        self.assertEqual(quality(old), '30000')
        tuned = self.call('set', '--bitrate-mode', 'cbr', '--video-bitrate-kbps', '42000')
        self.assertEqual(quality(tuned), '42000')
        self.assertEqual(quality(dict(old, bitrateMode='vbr')), 'very_high')
        self.assertEqual(quality(dict(old, bitrateMode='qp')), 'very_high')

    def test_failure_reports_encoder_reason_before_usage(self):
        mod = load_module()
        log = self.root/'recorder.log'
        log.write_text('gsr error: -q requires an integer\nusage: gpu-screen-recorder [many options]\n')
        self.assertEqual(mod.recorder_error(log, 'Failed'), 'gsr error: -q requires an integer')


class RecorderWorkflowTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home = Path(tmp.name)
        self.bin = self.home / '.local/bin'
        self.bin.mkdir(parents=True)
        (self.bin / 'recordctl').symlink_to(RECORDCTL)
        self.script = REPO / 'dots/.config/quickshell/ii/scripts/videos/record.sh'
        self.env = dict(HOME=str(self.home), PATH=str(self.bin), RECORDCTL_NO_NOTIFY='1',
                        XDG_RUNTIME_DIR=str(self.home / 'runtime'), RECORDCTL_POWER_SUPPLY_DIR=str(self.home))
        (self.bin / 'python3').symlink_to(os.sys.executable)
        (self.bin / 'bash').symlink_to('/usr/bin/bash')
        self.stub('slurp', """
with (home/'pickers').open('a') as f: f.write('selected\\n')
while not (home/'region').exists(): time.sleep(.02)
print((home/'region').read_text())
""")
        self.stub('gpu-screen-recorder', """
if (home/'reject').exists():
    sys.exit('gsr error: unsupported option\\nusage: gpu-screen-recorder [long options]')
output = Path(sys.argv[sys.argv.index('-o')+1])
with (home/'requests').open('a') as f: f.write(json.dumps(sys.argv[1:])+'\\n')
def save(sig, frame):
    time.sleep(.35)
    output.write_bytes(b'fixture')
    sys.exit(0)
signal.signal(signal.SIGINT, save)
while True: signal.pause()
""")
        self.stub('ffprobe', """
print(json.dumps({} if (home/'corrupt').exists() else
    {'streams':[{'width':64,'height':48}], 'packets':[{'size':'250'}]}))
""")
        self.addCleanup(self.cleanup_session)

    def stub(self, name, body):
        path = self.bin / name
        path.write_text('#!/usr/bin/python3\nimport sys,time,signal,json\nfrom pathlib import Path\nhome=Path.home()\n' + body)
        path.chmod(0o755)

    def call(self, *args, check=True):
        done = subprocess.run(args, env=self.env, capture_output=True, text=True, timeout=6, check=check)
        return json.loads(done.stdout)

    def status(self):
        return self.call(RECORDCTL, 'status', '--live')

    def spawn(self, *args):
        proc = subprocess.Popen(args, env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        self.addCleanup(self.reap, proc)
        return proc

    def reap(self, proc):
        if proc.poll() is None:
            proc.terminate()
        proc.wait(timeout=4)

    def cleanup_session(self):
        self.call(RECORDCTL, 'stop', check=False)

    def wait_phase(self, phase):
        for _ in range(45):
            status = self.status()
            if status['phase'] == phase:
                return status
            time.sleep(.025)
        self.fail(f'Expected {phase}, got {status}')

    def test_cancel_then_click_twice_saves_with_one_picker_per_start(self):
        picker = self.spawn(self.script)
        self.wait_phase('selecting')
        self.assertEqual(self.call(self.script)['lastResult']['outcome'], 'cancelled')
        picker.wait(timeout=3)
        self.assertFalse((self.home / 'requests').exists())
        (self.home / 'region').write_text('10,20 100x80')
        started = self.call(self.script)
        self.assertEqual(started['phase'], 'recording')
        args = json.loads((self.home / 'requests').read_text())
        self.assertIn('default_output', args)
        self.assertIn('100x80+10+20', args)
        stopping = self.spawn(self.script)
        self.wait_phase('stopping')
        self.assertEqual(self.call(self.script)['phase'], 'stopping')
        self.assertEqual(stopping.wait(timeout=4), 0)
        saved = self.wait_phase('idle')['lastResult']
        self.assertEqual(saved['outcome'], 'saved')
        self.assertEqual(saved['output'], started['activeOutput'])
        self.assertTrue(Path(saved['output']).is_file())
        self.call(RECORDCTL, 'stop')
        self.assertEqual(len((self.home / 'pickers').read_text().splitlines()), 2)

    def test_shortcut_supplied_region_stays_silent_and_failed_file_is_kept(self):
        self.call(self.script, '--region', '-20,8 100x80')
        args = json.loads((self.home / 'requests').read_text())
        self.assertNotIn('-a', args)
        self.assertFalse((self.home / 'pickers').exists())
        (self.home / 'corrupt').touch()
        end = self.call(RECORDCTL, 'stop', check=False)['lastResult']
        self.assertEqual(end['outcome'], 'failed')
        self.assertTrue(Path(end['output']).is_file())

    def test_failed_launch_and_missing_picker_surface_in_live_status(self):
        (self.home / 'reject').touch()
        self.call(RECORDCTL, 'start', '--fullscreen', check=False)
        error = self.status()['lastResult']
        self.assertEqual(error['outcome'], 'failed')
        self.assertEqual(error['message'], 'gsr error: unsupported option')
        (self.bin / 'slurp').unlink()
        self.call(self.script, check=False)
        self.assertIn('region picker', self.status()['lastResult']['message'])

    def test_same_pid_with_different_birth_is_never_signalled(self):
        other = self.spawn('/usr/bin/sleep', '30')
        run = Path(self.env['XDG_RUNTIME_DIR'])
        run.mkdir()
        (run / 'dots-recorder.json').write_text(json.dumps(dict(phase='recording', pid=other.pid, startTicks='1', boot='stale')))
        self.assertEqual(self.call(RECORDCTL, 'stop')['lastResult']['outcome'], 'failed')
        self.assertIsNone(other.poll())


if __name__ == '__main__':
    unittest.main()
