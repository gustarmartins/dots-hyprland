"""Concurrency, lock scoping, live fallback, and multi-receipt tests for vminfo."""
import contextlib
import fcntl
import io
import os
from pathlib import Path
import pwd
import runpy
import tempfile
import unittest
from unittest.mock import Mock, patch

SRC = Path(__file__).resolve().parents[1] / 'dots/.local/bin/vminfo'


class FakeChild:
    _next_pid = 40000

    def __init__(self, command, log_file, *, rc=0, initial_output=''):
        FakeChild._next_pid += 1
        self.pid = FakeChild._next_pid
        self.command = list(command)
        self._log = log_file
        self._rc = rc
        self.returncode = None
        if initial_output:
            os.write(self._log.fileno(), initial_output.encode())

    def poll(self):
        return self.returncode

    def finish(self, rc=None, output=''):
        if output:
            os.write(self._log.fileno(), output.encode())
        self.returncode = self._rc if rc is None else rc


def make_row(pid, comm, *, rss=0, swap=0, start=None, uid=None):
    uid = os.getuid() if uid is None else uid
    start = int(pid) * 10 if start is None else start
    return {
        'pid': str(pid),
        'comm': comm,
        'raw_comm': comm,
        'cmdline': f'/usr/bin/{comm}',
        'uid': uid,
        'user': pwd.getpwuid(os.getuid()).pw_name,
        'start': start,
        'owned': uid == os.getuid(),
        'rss': rss,
        'swap': swap,
        'total_mem': rss + swap,
        'pcpu': 0.0,
        'pmem': 0.1,
        'state': 'S',
        'oom_score': 100,
        'elapsed': 60,
        'threads': 2,
    }


class ConcurrentActionsTests(unittest.TestCase):
    def setUp(self):
        self.home = tempfile.TemporaryDirectory()
        self.lock_file = tempfile.NamedTemporaryFile()
        self.env_patch = patch.dict(os.environ, XDG_CONFIG_HOME=self.home.name,
                                    XDG_STATE_HOME=self.home.name)
        self.env_patch.start()
        self.lib = runpy.run_path(str(SRC))
        self.scope = self.lib['DashboardAction'].__init__.__globals__
        self.scope['_ZRAM_ACTION_LOCK'] = self.lock_file.name
        self.children = []

    def tearDown(self):
        self.env_patch.stop()
        self.lock_file.close()
        self.home.cleanup()

    def _fake_popen(self, command, stdin=None, stdout=None, stderr=None, process_group=None):
        child = FakeChild(command, stdout, initial_output=f'started {command[-1]}\n')
        self.children.append(child)
        return child

    def _ident_map(self, *rows):
        return {str(r['pid']): {'start': r['start'], 'uid': r['uid']} for r in rows}

    def test_manager_allows_unswap_and_writeback_while_forceswap_runs(self):
        row_a = make_row(101, 'alpha', rss=128 << 20, swap=0)
        row_b = make_row(202, 'beta', rss=16 << 20, swap=64 << 20)
        idents = self._ident_map(row_a, row_b)
        manager = self.lib['ProcessManager']()
        term = Mock()

        with patch.dict(self.scope,
                        read_process_identity=lambda pid: idents.get(str(pid)),
                        get_zram_stats=lambda *a, **kw: {'huge': 4, 'busy': False}), \
             patch.object(self.scope['subprocess'], 'Popen', side_effect=self._fake_popen):
            manager.enter([row_a, row_b], False)
            self.assertTrue(manager.select(row_a))
            manager.handle_key('f', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 1)
            fs_job = manager.action.running_jobs[0]
            self.assertEqual(fs_job.op, 'forceswap')
            self.assertEqual(fs_job.target_pids, frozenset({'101'}))

            # Clear selection, tick row B, and run unswap while forceswap is still active.
            manager.handle_key('c', term, 0, 0, 10)
            self.assertTrue(manager.select(row_b))
            manager.handle_key('u', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 2)
            us_job = manager.action.running_jobs[1]
            self.assertEqual(us_job.op, 'unswap')
            self.assertEqual(us_job.target_pids, frozenset({'202'}))

            # Also launch ZRAM writeback while both forceswap and unswap are running.
            manager.action.start('w', term, [row_a, row_b], 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 3)
            wb_job = manager.action.running_jobs[2]
            self.assertEqual(wb_job.op, 'writeback')
            self.assertEqual(wb_job.resources, frozenset({'zram'}))
            self.assertTrue(manager.action.display_status().startswith('[3 running]'))

            # Finish writeback first; forceswap and unswap remain running and visible.
            wb_job.child.finish(0, 'wrote 16M\n')
            self.assertTrue(manager.action.poll())
            self.assertTrue(manager.action.consume_refresh())
            self.assertFalse(manager.action.consume_refresh())
            self.assertEqual(len(manager.action.running_jobs), 2)
            self.assertIn('[2 running]', manager.action.display_status())
            self.assertIn('wrote 16M', manager.action.display_status())

            # Finish the remaining two in the same tick.
            fs_job.child.finish(0, 'forceswap done\n')
            us_job.child.finish(0, 'unswap done\n')
            self.assertTrue(manager.action.poll())
            self.assertEqual(manager.action.running_jobs, [])
            self.assertIsNone(manager.action.child)
            self.assertIsNone(manager.action.log)
            self.assertIn('forceswap done', manager.action.display_status())
            self.assertIn('unswap done', manager.action.display_status())

    def test_same_pid_memory_action_blocks_overlap_but_signal_always_allowed(self):
        row_a = make_row(303, 'gamma', rss=64 << 20, swap=32 << 20)
        idents = self._ident_map(row_a)
        manager = self.lib['ProcessManager']()
        term = Mock()

        with patch.dict(self.scope,
                        read_process_identity=lambda pid: idents.get(str(pid))), \
             patch.object(self.scope['subprocess'], 'Popen', side_effect=self._fake_popen):
            manager.enter([row_a], False)
            self.assertTrue(manager.select(row_a))
            manager.handle_key('f', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 1)
            fs_child = manager.action.running_jobs[0].child

            # Same PID unswap and duplicate forceswap are blocked while forceswap runs.
            manager.handle_key('u', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 1)
            self.assertIn('PID 303 busy', manager.action.status)

            manager.handle_key('f', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 1)
            self.assertIn('PID 303 busy', manager.action.status)

            # Signaling the exact same PID is still allowed concurrently.
            manager.handle_key('x', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 2)
            self.assertEqual(manager.action.running_jobs[1].op, 'signal')

            # Once forceswap exits, unswap on PID 303 succeeds immediately even before explicit poll().
            fs_child.finish(0, 'done\n')
            manager.handle_key('u', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 2)  # signal + unswap
            self.assertEqual(manager.action.running_jobs[-1].op, 'unswap')
            for job in list(manager.action.running_jobs):
                job.child.finish(0, 'ok\n')
            manager.action.poll()

    def test_zram_lock_serializes_writeback_and_recompress_except_status(self):
        action = self.lib['DashboardAction']()
        term = Mock()

        with patch.dict(self.scope,
                        get_zram_stats=lambda *a, **kw: {'huge': 5, 'busy': False}), \
             patch.object(self.scope['subprocess'], 'Popen', side_effect=self._fake_popen):
            action.start('w', term, [], 0, 10)
            self.assertEqual(len(action.running_jobs), 1)
            wb_child = action.running_jobs[0].child

            # Recompress and another writeback serialize on zram lock without suspending.
            action.start('r', term, [], 0, 10)
            self.assertEqual(len(action.running_jobs), 1)
            self.assertIn('zRAM lock', action.status)
            term.suspend.assert_not_called()

            action.start('w', term, [], 0, 10, override='incompressible')
            self.assertEqual(len(action.running_jobs), 1)
            self.assertIn('zRAM lock', action.status)

            # Read-only 'W' -> 'status' is allowed concurrently even while writeback runs.
            with patch.dict(self.scope, keyboard_input=Mock(side_effect=['status', 'y'])), \
                 contextlib.redirect_stdout(io.StringIO()):
                action.start('W', term, [], 0, 10)
            self.assertEqual(len(action.running_jobs), 2)
            self.assertEqual(action.running_jobs[-1].op, 'writeback-status')

            wb_child.finish(0, 'wb ok\n')
            action.running_jobs[-1].child.finish(0, 'status ok\n')
            action.poll()

            # External flock on _ZRAM_ACTION_LOCK blocks zRAM mutations cleanly.
            with open(self.lock_file.name, 'a') as ext_lock:
                fcntl.flock(ext_lock, fcntl.LOCK_EX)
                with patch.dict(self.scope, zram_busy_label=lambda *a, **kw: 'CryoD writeback PID 777'):
                    action.start('r', term, [], 0, 10)
                self.assertEqual(len(action.running_jobs), 0)
                self.assertIn('CryoD writeback PID 777', action.status)
                fcntl.flock(ext_lock, fcntl.LOCK_UN)

    def test_park_and_unpark_concurrency_and_lock_boundaries(self):
        row_a = make_row(401, 'alpha', rss=64 << 20, swap=0)
        row_b = make_row(402, 'beta', rss=64 << 20, swap=0)
        row_c = make_row(403, 'parkedapp', rss=1 << 20, swap=128 << 20)
        idents = self._ident_map(row_a, row_b, row_c)
        groups = [{
            'id': 'abc123', 'label': 'parkedapp', 'mode': 'disk', 'state': 'parked',
            'rss': 1 << 20, 'swap': 128 << 20,
            'processes': [{'pid': 403, 'start': row_c['start'], 'uid': row_c['uid'], 'name': 'parkedapp'}],
        }]
        manager = self.lib['ProcessManager']()
        term = Mock()

        with patch.dict(self.scope,
                        read_process_identity=lambda pid: idents.get(str(pid)),
                        get_zram_stats=lambda *a, **kw: {'huge': 2, 'busy': False},
                        _fetch_parked_groups_json=lambda exe: groups), \
             patch.object(self.scope['subprocess'], 'Popen', side_effect=self._fake_popen), \
             contextlib.redirect_stdout(io.StringIO()):
            manager.enter([row_a, row_b, row_c], False)
            manager.select(row_a)
            manager.handle_key('f', term, 0, 0, 10)
            manager.action.start('w', term, [row_a, row_b, row_c], 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 2)
            fs_child = manager.action.running_jobs[0].child
            wb_child = manager.action.running_jobs[1].child

            # Unpark runs concurrently with BOTH forceswap and writeback.
            manager.handle_key('c', term, 0, 0, 10)
            manager.select(row_c)
            manager.handle_key('o', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 3)
            unpark_child = manager.action.running_jobs[-1].child
            self.assertEqual(manager.action.running_jobs[-1].op, 'unpark')

            # Second apppark action while unpark runs is blocked on apppark lock.
            manager.handle_key('c', term, 0, 0, 10)
            manager.select(row_b)
            manager.handle_key('p', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 3)
            self.assertIn('apppark lock', manager.action.status)

            # Finish unpark; now park --mode disk fails zRAM lock while writeback still runs,
            # whereas park --mode ram on disjoint PID 402 succeeds concurrently!
            unpark_child.finish(0, 'unparked\n')
            manager.action.poll()

            with patch.dict(self.scope, keyboard_input=Mock(return_value='d')):
                manager.handle_key('p', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 2)
            self.assertIn('zRAM lock', manager.action.status)
            self.assertIn('[r]am', manager.action.status)

            with patch.dict(self.scope, keyboard_input=Mock(return_value='r')):
                manager.handle_key('p', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 3)
            park_ram_child = manager.action.running_jobs[-1].child
            self.assertEqual(manager.action.running_jobs[-1].op, 'park')
            self.assertEqual(manager.action.running_jobs[-1].resources, frozenset({'apppark'}))

            # Finish park (ram) and writeback; park --mode disk on PID 402 now runs alongside forceswap (PID 401).
            park_ram_child.finish(0, 'parked ram\n')
            wb_child.finish(0, 'wb done\n')
            manager.action.poll()
            with patch.dict(self.scope, keyboard_input=Mock(return_value='d')):
                manager.handle_key('p', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 2)
            self.assertEqual(manager.action.running_jobs[-1].resources, frozenset({'apppark', 'zram'}))

            fs_child.finish(0, 'fs done\n')
            manager.action.running_jobs[-1].child.finish(0, 'parked disk\n')
            manager.action.poll()

    def test_frozen_manager_live_memory_fallback_for_unswap(self):
        row = make_row(505, 'delta', rss=32 << 20, swap=0)
        idents = self._ident_map(row)
        manager = self.lib['ProcessManager']()
        term = Mock()

        with patch.dict(self.scope,
                        read_process_identity=lambda pid: idents.get(str(pid)),
                        _read_proc_field=lambda pid, field: 'VmSwap:\t2048 kB\n' if field == 'status' else ''), \
             patch.object(self.scope['subprocess'], 'Popen', side_effect=self._fake_popen):
            manager.enter([row], False)
            manager.select(row)
            manager.handle_key('u', term, 0, 0, 10)
            self.assertEqual(len(manager.action.running_jobs), 1)
            self.assertEqual(manager.action.running_jobs[0].op, 'unswap')
            manager.action.running_jobs[0].child.finish(0, 'recovered\n')
            manager.action.poll()

    def test_receipt_browser_and_history_pruning(self):
        action = self.lib['DashboardAction']()
        term = Mock()

        with patch.object(self.scope['subprocess'], 'Popen', side_effect=self._fake_popen):
            j1 = action.submit(['/bin/true', 'one'], 'job one', op='signal')
            j2 = action.submit(['/bin/true', 'two'], 'job two', op='signal')
            j1.child.finish(0, 'output-one\n')
            action.poll()
            # j1 is finished (FD closed, output captured); j2 is still running (live FD).
            self.assertIsNone(j1.log)
            self.assertIsNotNone(j2.log)

            buf = io.StringIO()
            with patch.dict(self.scope, keyboard_input=Mock(side_effect=['1', ''])), \
                 contextlib.redirect_stdout(buf):
                action.show(term)
            rendered = buf.getvalue()
            self.assertIn('Action receipts (2)', rendered)
            self.assertIn('job one', rendered)
            self.assertIn('job two', rendered)
            self.assertIn('output-one', rendered)
            self.assertEqual(term.suspend.call_count, 1)
            self.assertEqual(term.resume.call_count, 1)

            # History pruning keeps completed receipts bounded without evicting running j2.
            for idx in range(25):
                job = action.submit(['/bin/true', str(idx)], f'done {idx}', op='signal')
                job.child.finish(0, f'line {idx}\n')
                action.poll()
            self.assertIn(j2, action.jobs)
            completed = [j for j in action.jobs if j.child is None]
            self.assertEqual(len(completed), action.MAX_COMPLETED_RECEIPTS)

            j2.child.finish(0, 'output-two\n')
            action.poll()
            self.assertIsNone(action.log)

    def test_dashboard_mode_concurrent_actions_and_writeback_pid_conflicts(self):
        row_a = make_row(601, 'alpha', rss=64 << 20, swap=0)
        row_b = make_row(602, 'beta', rss=0, swap=64 << 20)
        row_c = make_row(603, 'gamma', rss=0, swap=64 << 20)
        idents = self._ident_map(row_a, row_b, row_c)
        rows = [row_a, row_b, row_c]
        action = self.lib['DashboardAction']()
        term = Mock()

        with patch.dict(self.scope,
                        read_process_identity=lambda pid: idents.get(str(pid)),
                        get_zram_stats=lambda *a, **kw: {'huge': 3, 'busy': False}), \
             patch.object(self.scope['subprocess'], 'Popen', side_effect=self._fake_popen), \
             contextlib.redirect_stdout(io.StringIO()):
            # Dashboard mode forceswap on PID 601, then concurrent unswap on PID 602, then signal on 601.
            with patch.dict(self.scope, keyboard_input=Mock(side_effect=['601'])):
                action.start('f', term, rows, 0, 10)
            with patch.dict(self.scope, keyboard_input=Mock(side_effect=['602'])):
                action.start('u', term, rows, 0, 10)
            with patch.dict(self.scope, keyboard_input=Mock(side_effect=['601', 'TERM'])):
                action.start('k', term, rows, 0, 10)
            self.assertEqual(len(action.running_jobs), 3)

            # Targeted writeback pid on busy PID 601 is blocked on PID conflict.
            with patch.dict(self.scope, keyboard_input=Mock(side_effect=['pid', '601', '8M', 'y'])):
                action.start('W', term, rows, 0, 10)
            self.assertEqual(len(action.running_jobs), 3)
            self.assertIn('PID 601 busy', action.status)

            # Targeted writeback pid on disjoint PID 603 succeeds concurrently alongside forceswap+unswap+signal!
            with patch.dict(self.scope, keyboard_input=Mock(side_effect=['pid', '603', '8M', 'y'])):
                action.start('W', term, rows, 0, 10)
            self.assertEqual(len(action.running_jobs), 4)
            self.assertEqual(action.running_jobs[-1].op, 'writeback-pid')
            self.assertEqual(action.running_jobs[-1].resources, frozenset({'zram', 'apppark'}))
            self.assertEqual(action.running_jobs[-1].target_pids, frozenset({'603'}))

            for job in list(action.running_jobs):
                job.child.finish(0, 'ok\n')
            action.poll()
            self.assertIsNone(action.log)


if __name__ == '__main__':
    unittest.main()
