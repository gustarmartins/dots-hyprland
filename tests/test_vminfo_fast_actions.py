"""Desktop fast keys, receipts, saved parameters and mouse framing."""
import os
from pathlib import Path
import runpy
import tempfile
import unittest
from unittest.mock import patch

SRC = Path(__file__).resolve().parents[1] / 'dots/.local/bin/vminfo'
vm = runpy.run_path(str(SRC))
settings = vm['ACTION_DEFAULTS']


class FastActions(unittest.TestCase):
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
        for count, expected in [(0, 'idle'), (12, 'huge')]:
            with patch.dict(build.__globals__, get_zram_stats=lambda: {'huge': count}):
                self.assertEqual(build('w', settings, False)[0][-2:], ['writeback', expected])
        for key, mode in [('w', 'huge'), ('w', 'incompressible'), ('r', 'huge'), ('r', 'all')]:
            command, label = build(key, {**settings, 'max_work': '8M'}, False, mode)
            self.assertIn(mode, command)
            if key == 'r':
                self.assertEqual(int(command[-1]), (8 << 20) // os.sysconf('SC_PAGE_SIZE'))
        args, _ = build('w', {**settings, 'write_mode': 'idle', 'allowance': '!8M', 'mark': 'existing'}, False)
        self.assertEqual(args[-5:], ['--amount', '8M', '--override-manual-budget', '--mark', 'existing'])

    def test_defaults_round_trip_and_split_mouse_across_prompt(self):
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, XDG_CONFIG_HOME=home):
            self.assertEqual(vm['action_settings']()['signal'], 'TERM')
            self.assertTrue(vm['save_display_settings']({'signal': 'STOP'}, vm['action_settings_path']()))
            self.assertEqual(vm['action_settings']()['signal'], 'STOP')
        decode = vm['decode_tty']
        for packet in (b'\x1b[Mfxw', b'\x1b[<64;1;2M', b'\x1b[<0;1;2m', b'\x9bMfxw',
                       b'\x1b[200~qXw;\x1b[201~'):
            for split in range(1, len(packet)):
                self.assertEqual(decode(packet[:split]), [])
                self.assertEqual(decode(packet[split:], text=True), [])
                self.assertEqual(decode(b'k'), ['k'])
