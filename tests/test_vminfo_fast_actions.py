"""Desktop fast keys, receipts, saved parameters and mouse framing."""
import os
import io
from contextlib import redirect_stdout
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

SRC = Path(__file__).resolve().parents[1] / 'dots/.local/bin/vminfo'
vm = runpy.run_path(str(SRC))
settings = vm['ACTION_DEFAULTS']


class FastActions(unittest.TestCase):
    def test_unswap_footer_shows_the_action_result_above_run_monitor_statistics(self):
        from types import SimpleNamespace
        for code, size, expected in ((4, 8192, '8192 KiB across all mappings'), (0, 0, '1 completed')):
            with tempfile.TemporaryFile() as log:
                lines = [f'[*] PID 47 mapped swap: {size} KiB across all mappings. Shared aliases can repeat.']
                if code:
                    lines.append("[!] Partial result: swap remains across this process's mappings after the private pass.")
                lines.extend([f'[*] Summary: {int(code == 0)} completed, {int(code != 0)} incomplete/refused.',
                              '[*] Incident summary: 0 OOM', '[*] Finished after 0.0s; final memory: available 3 GiB'])
                log.write('\n'.join(lines).encode())
                log.flush()
                job = SimpleNamespace(log=log, op='unswap', returncode=code, target_pids={'47'})
                self.assertIn(expected, vm['DashboardAction']._finalize_log(job))
                self.assertIn('final memory', job.output)

    def test_explicit_unswap_keeps_a_process_with_shared_swap_and_no_vmswap(self):
        choose = vm['resolve_process_selection']
        proc = dict(pid='47', comm='fixture', swap=0, rss=4096)
        with patch.dict(choose.__globals__, sort_processes=lambda procs, view: procs,
                        _proc_has_action_memory=lambda *args: False):
            self.assertEqual(choose('47', [proc], 0, 'unswap')[0], [proc])
            selected, _, skipped, _ = choose('all', [proc], 0, 'unswap')
            self.assertFalse(selected)
            self.assertIn('VmSwap', skipped[0][1])

    def test_inspector_distinguishes_missing_and_aliased_swap_and_checks_identity(self):
        inspect = vm['run_process_inspector']
        class Terminal:
            def suspend(self): pass
        target = dict(pid='47', comm='fixture')
        for raw, phrase in ((None, 'Mapped swap unavailable'), ('SwapPss: 0 kB\nSwap: 8192 kB', 'Mapped swap: 8192 KiB'),
                            ('Swap: 0 kB', 'Mapped swap: 0 KiB')):
            stream = io.StringIO()
            with patch.dict(inspect.__globals__, _read_proc_field=lambda pid, key: raw if key == 'smaps_rollup' else '',
                            read_process_identity=lambda pid: (42, 1000), return_to_dashboard=lambda term: None), redirect_stdout(stream):
                inspect(target, Terminal(), (42, 1000))
            self.assertIn(phrase, stream.getvalue())
        identities = iter([(42, 1000), (43, 1000)])
        stream = io.StringIO()
        with patch.dict(inspect.__globals__, _read_proc_field=lambda pid, key: 'Swap: 8192 kB',
                        read_process_identity=lambda pid: next(identities), return_to_dashboard=lambda term: None), redirect_stdout(stream):
            inspect(target, Terminal(), (42, 1000))
        self.assertNotIn('8192 KiB', stream.getvalue())

    def test_full_and_bounded_commands_keep_identity_tokens(self):
        ids = {'123': {'start': 42, 'uid': os.getuid()}}
        for key in ('f', 'u'):
            build = vm['process_command']
            quick, _ = build(key, ids, settings, False)
            self.assertEqual(quick[-2:], ['--_resolved', f'123:42:{os.getuid()}'])
            self.assertEqual('--_force-resolved' in quick, key == 'u')
            self.assertNotIn('--max-advice', quick)
            with patch.dict(build.__globals__, keyboard_input=lambda _: '32M' if key == 'f' else 'guarded'):
                reviewed, _ = build(key, ids, settings, True)
            self.assertEqual(reviewed[-2:], quick[-2:])
            if key == 'f':
                self.assertEqual(reviewed[reviewed.index('--max-advice') + 1], '32m')
            else:
                self.assertNotIn('--_force-resolved', reviewed)

    def test_auto_and_exact_writeback_modes_and_saved_caps(self):
        build = vm['zram_command']
        for count in (0, 12):
            with patch.dict(build.__globals__, get_zram_stats=lambda: {'huge': count}):
                self.assertEqual(build('w', settings, False)[0][-1], 'writeback-auto')
        for key, mode in [('w', 'huge'), ('w', 'incompressible'), ('r', 'huge'), ('r', 'all')]:
            command, label = build(key, {**settings, 'max_work': '8M'}, False, mode)
            self.assertIn(mode if key=='r' else 'writeback-'+mode, command)
            if key == 'r':
                self.assertEqual(int(command[-1]), (8 << 20) // os.sysconf('SC_PAGE_SIZE'))
        args, _ = build('w', {**settings, 'write_mode': 'idle', 'allowance': '!8M', 'mark': 'existing'}, False)
        self.assertEqual(args[-5:], ['--amount', '8M', '--override-manual-budget', '--mark', 'existing'])

    def test_recompress_reaches_common_dispatcher_with_exact_reviewed_parameters(self):
        with tempfile.TemporaryDirectory() as root, patch.dict(os.environ, XDG_CONFIG_HOME=root, HOME=root):
            scripts = Path(root)/'quickshell/ii/scripts'
            scripts.mkdir(parents=True)
            panel = scripts/'memory-panel.py'
            panel.touch()
            opts = dict(settings, recomp_mode='idle', priority='2', age='31', max_work='8M')
            dispatch = vm['zram_command']
            legacy, _ = dispatch('r', opts, False)
            self.assertIn('memory-tool-apply', legacy[3])
            (scripts/'memory_history.py').touch()
            shared, _ = dispatch('r', opts, False)
            self.assertIn(str(panel), shared)
            self.assertEqual(shared[shared.index('terminal')+1:], ['recompress-run','idle','2','31',str(8*1024**2//os.sysconf('SC_PAGE_SIZE'))])

    def test_defaults_round_trip_and_split_mouse_across_prompt(self):
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, XDG_CONFIG_HOME=home):
            self.assertEqual(vm['action_settings']()['signal'], 'KILL')
            self.assertTrue(vm['save_display_settings']({'signal': 'STOP'}, vm['action_settings_path']()))
            self.assertEqual(vm['action_settings']()['signal'], 'STOP')
        decode = vm['decode_tty']
        for packet in (b'\x1b[Mfxw', b'\x1b[<64;1;2M', b'\x1b[<0;1;2m', b'\x9bMfxw',
                       b'\x1b[200~qXw;\x1b[201~'):
            for split in range(1, len(packet)):
                self.assertEqual(decode(packet[:split]), [])
                self.assertEqual(decode(packet[split:], text=True), [])
                self.assertEqual(decode(b'k'), ['k'])
