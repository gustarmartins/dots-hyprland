from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/'dots/.config/quickshell/ii/scripts'))
from memory_terminal import EIO, terminal_report


class TerminalReport(unittest.TestCase):
    def render(self, bd, *, outcome='completed', cap=1024, extra='', one=False, color=False):
        output = (f'memory-tool: WARNING: GPU 13% busy\n{EIO}\n'
                  f'zram writeback exhausted its verified pass budget: {cap} MiB written\n'
                  f'zram writeback burst finished: mode=idle\nbd_stat: {bd}\n{extra}')
        return terminal_report('writeback-idle', {'zram_used': 2**30}, {'zram_used': 2**29},
                               output, outcome, oneline=one, color=color, quota=(2**18,2**20))

    def test_both_reported_passes(self):
        for bd in ('247049 281875 1241280 -> 509082 281952 1503424',
                   '508249 282780 1503424 -> 770174 282967 1765568'):
            result = self.render(bd, color=True)
            for s in ('\033[1;36m▸ Writeback · idle', '262,144 × 4 KiB','Read back','1 GiB reached',
                      'GPU 13% busy','25%','Quota used now','System ZRAM in use'):
                self.assertIn(s,result)
            self.assertNotIn(EIO,result)
        brief = self.render(bd, one=True)
        self.assertNotIn('\n',brief)
        self.assertNotIn('\033',brief)
        self.assertIn('1 GiB reached',brief)

    def test_partial_failed_cancelled_and_conflicting_receipts_keep_eio(self):
        bd = '0 0 0 -> 0 0 262144'
        for args in [dict(cap=512),dict(outcome='cancelled'),dict(outcome='failed'),
                     dict(extra='cryod_written_kb=1'),dict(extra=EIO)]:
            out = self.render(bd, **args)
            self.assertIn(EIO,out)
            self.assertNotIn('1 GiB reached',out)
        self.assertIn(EIO,self.render('0 0 0 -> 0 0 1'))

    def test_recompression_and_other_memory_actions(self):
        out=terminal_report('recompress-run',{},{},'compressed/allocated bytes: 8192 16384 -> 4096 8192',
                            'completed',oneline=False,color=False)
        self.assertIn('16 KiB → 8 KiB',out)
        self.assertIn('8 KiB → 4 KiB',out)
        out=terminal_report('compact-memory',{'chunks':1},{'chunks':3},'',
                            'completed',oneline=False,color=True)
        self.assertIn('\033[32m+2',out)
        self.assertNotIn('<font',out)

    def test_conflicting_write_counts_never_claim_a_disk_amount(self):
        out = 'bd_stat: 12 3 100 -> 16 3 104\ncryod_written_kb=0'
        for output in (out, out + '\n' + out):
            text = terminal_report('writeback-all', {}, {}, output, 'completed', oneline=True, color=False)
            self.assertIn('counter', text)
            self.assertNotIn('Written to backing', text)
            self.assertNotIn('16 KiB', text)

    def test_failed_counter_report_keeps_worker_reason(self):
        output = 'memory-tool: WARNING: GPU 36% busy\nmemory-tool: no available backing device\nbd_stat: 10 0 10 -> 10 0 10'
        text = terminal_report('writeback-all', {}, {}, output, 'failed', oneline=True, color=False)
        self.assertIn('no available backing device', text)
        self.assertIn('0 B', text)
