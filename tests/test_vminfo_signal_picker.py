#!/usr/bin/env python3
"""Exercise quick and reviewed signal bindings on disposable children."""
import contextlib
import io
import os
from pathlib import Path
import runpy
import signal
import subprocess
import tempfile
import unittest
from unittest.mock import Mock, patch

SOURCE = Path(__file__).resolve().parents[1] / 'dots/.local/bin/vminfo'


class SignalPicker(unittest.TestCase):
    def test_review_remembers_only_confirmed_signal_and_quick_default_is_independent(self):
        with tempfile.TemporaryDirectory() as home, patch.dict(os.environ, XDG_STATE_HOME=home,
                                                               XDG_CONFIG_HOME=home):
            lib = runpy.run_path(str(SOURCE))
            scope = lib['process_command'].__globals__
            manager = lib['ProcessManager']()
            term = Mock()
            with subprocess.Popen(['/usr/bin/sleep', '30']) as child:
                try:
                    pid = str(child.pid)
                    ident = lib['read_process_identity'](pid)
                    row = dict(pid=pid, comm='sleep', rss=4096, swap=0, **ident)
                    manager.enter([row], False)
                    self.assertTrue(manager.select(row))
                    def press(key, answers):
                        prompt = Mock(side_effect=answers)
                        with patch.dict(scope, keyboard_input=prompt), contextlib.redirect_stdout(io.StringIO()):
                            manager.handle_key(key, term, 0, 0, 10)
                        self.assertEqual(len(answers), prompt.call_count)
                        if manager.action.child:
                            self.assertEqual(manager.action.child.wait(4), 0)
                            self.assertTrue(manager.action.poll())
                        self.assertTrue(manager.active)
                        self.assertIn(pid, manager.selected)
                    press('X', ['STOP', 'n'])
                    self.assertEqual(lib['preferred_signal'](), 'TERM')
                    press('X', ['STOP', 'y'])
                    self.assertTrue(os.WIFSTOPPED(os.waitpid(child.pid, os.WUNTRACED)[1]))
                    self.assertEqual(lib['preferred_signal'](), 'STOP')
                    press('X', ['CONT', 'yes'])
                    term.reset_mock()
                    press('x', [])
                    self.assertEqual(child.wait(3), -signal.SIGTERM)
                    term.suspend.assert_not_called()
                    manager.refresh([])
                    self.assertFalse(manager.selected)
                    self.assertEqual(lib['preferred_signal'](), 'CONT')
                finally:
                    if child.poll() is None:
                        child.kill()
                    if manager.action.log:
                        manager.action.log.close()


if __name__ == '__main__':
    unittest.main()
