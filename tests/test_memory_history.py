from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import uuid

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'dots/.config/quickshell/ii/scripts'))
import memory_history as history


class ManualReceipts(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.path = self.root/'memory-tools/completions.json'

    def receipt(self):
        return history.result(uuid.uuid4().hex, 'writeback-idle', {}, {}, 'memory-tool: WARNING: GPU busy\n'
                              'writeback: [Errno 5] Input/output error\nbd_stat: 10 0 10 -> 10 0 10',
                              'failed', 1, 'Terminal', ['/usr/local/bin/memory-tool-apply','writeback','idle','900'])

    def test_parallel_completions_remain_readable_and_unique(self):
        events = [self.receipt() for _ in range(12)]
        with ThreadPoolExecutor(4) as pool:
            list(pool.map(lambda e: history.save(e, self.path), events))
        rows = history.read(self.path)
        self.assertEqual({e['id'] for e in rows}, {e['id'] for e in events})
        self.assertEqual(self.path.stat().st_mode & 0o777, 0o600)
        self.assertIn('Input/output error', rows[0]['detail'])
        self.assertIn('exit 1', rows[0]['detail'])
        self.assertNotIn('WARNING: GPU', rows[0]['detail'])
        history.save(rows[0], self.path)
        self.assertEqual(history.read(self.path), rows)

    def test_bounded_and_invalid_history_preserved(self):
        with patch.object(history, 'LIMIT', 2):
            for _ in range(4):
                history.save(self.receipt(), self.path)
            self.assertEqual(len(history.read(self.path)), 2)
        self.path.write_text('unexpected')
        with self.assertRaises(ValueError): history.save(self.receipt(), self.path)
        self.assertEqual(self.path.read_text(),'unexpected')
        self.path.unlink()
        os.mkfifo(self.path)
        with self.assertRaisesRegex(ValueError,'Invalid memory action'): history.read(self.path)
