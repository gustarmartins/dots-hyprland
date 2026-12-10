#!/usr/bin/env python3
"""Integration test for the systemd stop path using only a bounded, unprivileged sleep tree."""
from concurrent.futures import ThreadPoolExecutor
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch
import uuid

repo = Path(__file__).resolve().parents[1]
scripts = Path(os.environ.get('MEMORY_QML_SOURCE', repo / 'dots/.config/quickshell/ii')) / 'scripts'
sys.path.insert(0, str(scripts))
spec = importlib.util.spec_from_file_location('memory_panel', scripts / 'memory-panel.py')
panel = importlib.util.module_from_spec(spec)
spec.loader.exec_module(panel)


class NativeHelperLayoutTests(unittest.TestCase):
    def test_choose_the_installed_layout_and_the_service_owner_when_both_exist(self):
        with tempfile.TemporaryDirectory() as tmp:
            helpers = tuple(Path(tmp) / layout / 'memory-tool-apply' for layout in ('local', 'arch'))
            for path in helpers:
                path.parent.mkdir()
            helpers[1].touch()
            self.assertEqual(panel.pref.installed_native_helper(helpers), helpers[1])
            helpers[0].touch()
            for selected in helpers:
                start = '{ path=' + str(selected.with_name('cryod-desktop')) + ' ; argv[]=cryod-desktop --live ; }'
                with patch.object(subprocess, 'run', return_value=subprocess.CompletedProcess([], 0, start)):
                    self.assertEqual(panel.pref.installed_native_helper(helpers), selected)
            with patch.object(subprocess, 'run', return_value=subprocess.CompletedProcess([], 0, '')):
                self.assertIsNone(panel.pref.installed_native_helper(helpers))


def born(pid):
    try:
        return Path(f'/proc/{pid}/stat').read_text().rsplit(')',1)[1].split()[19]
    except FileNotFoundError:
        return None


def until(check):
    end = time.monotonic() + 10
    while time.monotonic() < end:
        result = check()
        if result:
            return result
        time.sleep(.05)
    raise AssertionError('Timed out waiting for ' + check.__name__)


class WritebackTileTests(unittest.TestCase):
    def test_display_and_submission_share_the_selected_mode_and_age(self):
        directory = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(panel.pref, 'SETTINGS', directory))
        self.enterContext(patch.object(panel.pref, 'native_active', return_value=True))
        self.enterContext(patch.object(panel, 'terminal_quota', return_value=(524288, 524288)))
        auto = panel.writeback_tile()
        self.assertEqual(auto['request'], ['run', 'writeback-auto'])
        self.assertTrue(auto['rescue'] and auto['capReached'])
        self.assertIn('2,048.0', auto['allowance'])
        prefs = directory / 'panel.json'
        prefs.write_text(json.dumps(dict(WRITEBACK_MODE='idle', AGE_IDLE=47)))
        reviewed = panel.writeback_tile()
        prefs.write_text(json.dumps(dict(WRITEBACK_MODE='huge', AGE_IDLE=98)))
        _, action, age = reviewed['request']
        self.assertFalse(reviewed['rescue'])
        self.assertEqual(reviewed['label'], 'Idle · 47 s')
        self.assertEqual(panel.pref.resolve(action, age, True)[1][1:], ['writeback', 'idle', '47'])


class OperationStatusTests(unittest.TestCase):
    def setUp(self):
        self.directory = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(panel, 'RUN', self.directory))
        self.enterContext(patch.object(panel, 'process_birth', return_value=None))
        self.token = uuid.uuid4().hex
        self.record, self.marker = panel.paths(self.token)
        self.record.write_text(json.dumps(dict(action='gpu-evict', supervisor=42, birth='100')))
        self.marker.write_text('requested')

    def listing(self, output, code=0):
        reply = subprocess.CompletedProcess([], code, stdout=output, stderr='')
        with patch.object(panel.subprocess, 'run', return_value=reply):
            return panel.operations()

    def test_manager_error_or_partial_reply_keeps_action_and_stop_request(self):
        for output, code in [('', 1), ('ActiveState=inactive\nMainPID=0\n', 0)]:
            with self.subTest(code=code):
                row, = self.listing(output, code)
                self.assertEqual((row['id'], row['state']), (self.token, 'Status unavailable'))
                self.assertTrue(self.record.exists())
                self.assertEqual(self.marker.read_text(), 'requested')

    def test_a_unit_still_draining_keeps_its_stop_request(self):
        row, = self.listing('LoadState=loaded\nActiveState=deactivating\nSubState=stop-sigterm\n'
                            'MainPID=0\nInvocationID=\nControlGroup=/system.slice/test.service\n')
        self.assertEqual(row['state'], 'Stopping')
        self.assertTrue(self.record.exists())

    def test_confirmed_absent_unit_and_gone_supervisor_retire_both_files(self):
        self.assertEqual(self.listing('LoadState=not-found\nActiveState=inactive\nSubState=dead\n'
                                      'MainPID=0\nInvocationID=\nControlGroup=\n', 4), [])
        self.assertFalse(self.record.exists())
        self.assertFalse(self.marker.exists())


def tree(unit):
    path = subprocess.check_output(['/usr/bin/systemctl','show',unit,'-p','ControlGroup','--value'],text=True).strip()
    if not path or Path(path).name != unit:
        return None
    try:
        pids = (Path('/sys/fs/cgroup') / path.lstrip('/') / 'cgroup.procs').read_text().split()
        names = [Path('/proc',pid,'comm').read_text().strip() for pid in pids]
        if 'bash' in names and 'sleep' in names:
            for pid in pids:
                ids = Path('/proc',pid,'status').read_text()
                assert f'Uid:\t{os.getuid()}\t{os.getuid()}\t' in ids
            return path, {pid: born(pid) for pid in pids}
    except FileNotFoundError:
        return None


def sandboxed_gpu_helper(root):
    # The installed GPU helper sees a private card and debug node. Only its dd
    # is substituted so cancellation can interrupt a reproducibly slow read.
    for relative, value in {
        'class/drm/card1/device/vendor':'0x1002',
        'class/drm/card1/device/gpu_busy_percent':'0',
        'class/drm/card1/device/mem_info_vram_used':'4096',
        'class/drm/card1/device/mem_info_vram_total':'8192',
        'kernel/debug/dri/1/amdgpu_evict_vram':'private fixture',
    }.items():
        dest=root/'sys'/relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_text(value)
    (root/'bin').mkdir()
    writer=root/'bin/dd'
    writer.write_text('#!/bin/sh\nexec /usr/bin/sleep 20\n')
    writer.chmod(0o755)
    return ['/usr/bin/bwrap','--unshare-all','--uid','0','--gid','0',
            '--ro-bind','/usr','/usr','--symlink','usr/bin','/bin',
            '--symlink','usr/lib','/lib','--symlink','usr/lib','/lib64',
            '--proc','/proc','--dev','/dev','--tmpfs','/run','--dir','/run/lock',
            '--ro-bind',str(root/'sys'),'/sys',
            '--ro-bind',str(panel.pref.LOCAL),'/act',
            '--ro-bind',str(root/'bin'),'/fixturebin','--setenv','PATH','/fixturebin:/usr/bin',
            '--','/bin/bash','/act','gpu-evict']


def retirement_test(gpu_fixture=None):
    assert os.getuid() != 0, 'Run from the normal user account'
    # Fixed release-owned executable drops root before the shell or sleep starts.
    payload = ['/usr/bin/setpriv','--reuid='+str(os.getuid()),'--regid='+str(os.getgid()),
               '--clear-groups','--no-new-privs','--','/usr/bin/bash','--noprofile','--norc',
               '-c','/usr/bin/sleep 20 & wait']
    if gpu_fixture is not None:
        payload=payload[:payload.index('--')+1] + sandboxed_gpu_helper(gpu_fixture)
    token = uuid.uuid4().hex
    title = 'gpu-evict'
    name = panel.unit(token)
    reports = []
    with tempfile.TemporaryDirectory(prefix='memory-stop-') as tmp, \
            patch.object(panel, 'RUN', Path(tmp)), patch.object(panel.memory_history,'FILE',Path(tmp)/'history/completions.json'), \
            patch.object(panel.pref,'native_active',return_value=False), \
            patch.object(panel.pref,'resolve',return_value=(title,payload)), \
            patch.object(panel,'notify',side_effect=lambda *args: reports.append(args)), \
            patch.object(panel,'snapshot',return_value={}):
        record, marker = panel.paths(token)
        record.write_text(json.dumps(dict(action=title,arg=None)))
        with ThreadPoolExecutor(max_workers=1) as pool:
            result = pool.submit(panel.worker,token)
            try:
                cgroup, identities = until(lambda: tree(name))
                active = next(op for op in panel.operations() if op['id'] == token)
                assert active['action'] == title and active['canCancel'], active
                panel.cancel(token)
                code = result.result(timeout=10)
                assert reports and reports[-1][4] == 'cancelled' and not reports[-1][5], (code,reports)
                assert code == 130, code
                until(lambda: all(born(pid) != start for pid, start in identities.items()))
                until(lambda: not (Path('/sys/fs/cgroup') / cgroup.lstrip('/')).exists())
                assert not record.exists() and not marker.exists()
                assert all(op['id'] != token for op in panel.operations())
                try:
                    panel.cancel(token)
                except ValueError:
                    pass
                else:
                    raise AssertionError('Retired operation still accepted cancellation')
                print(f'PASS cancellation receipt, {len(identities)} process identities retired, cgroup removed, stale ID rejected')
            finally:
                if not result.done():
                    # The unit is random, test-owned, and is bounded by sleep itself.
                    subprocess.run(['/usr/bin/sudo','-n','--','/usr/bin/systemctl','stop',name],
                                   capture_output=True,timeout=6)


if __name__ == '__main__':
    retirement_test()
    if panel.pref.LOCAL.is_file():
        with tempfile.TemporaryDirectory(prefix='memory-vram-stop-') as directory:
            retirement_test(Path(directory))
