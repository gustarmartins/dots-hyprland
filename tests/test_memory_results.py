#!/usr/bin/env python3
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'dots/.config/quickshell/ii/scripts'))
from memory_results import BLUE, GREEN, RED, describe, snapshot
import memory_results


class Completion(unittest.TestCase):
    def test_writeback_units_and_partial(self):
        title, body = describe('writeback-idle', {'zram_used':4000, 'written':0}, {'zram_used':2000, 'written':1400},
                               'bd_stat: 6 0 1024 -> 9 0 2048', 'cancelled')
        self.assertIn('cancelled', title)
        self.assertIn(f'{BLUE}">4 MiB', body)
        self.assertIn(f'{GREEN}">−2 KiB', body)
        self.assertIn('before the worker stopped', body)
        self.assertNotIn('freed', body)
        self.assertIn('4 KiB', describe('writeback-huge', {}, {}, 'cryod_written_kb=4', 'failed')[1])
        self.assertIn('16 MiB', describe('writeback-huge', {}, {}, '  wrote to NVMe 16 MiB', 'completed')[1])
        self.assertIn('No pages reached', describe('writeback-idle', {}, {}, 'No eligible pages: age too large', 'completed')[1])

    def test_shared_device_writes_and_skipped_actions(self):
        before = {'written': 0, 'zram_used': 4096}
        after = {'written': 2043324 * 1024, 'zram_used': 2048}
        body = describe('writeback-idle', before, after, '', 'cancelled')[1]
        self.assertIn('Device-wide writes during request', body)
        self.assertNotIn('Disk writes', body)
        body = describe('writeback-idle', before, after, 'No eligible pages: age exceeds uptime', 'completed')[1]
        self.assertIn('No pages reached', body)
        self.assertNotIn('writes', body)
        self.assertNotIn('ZRAM in use', body)
        body = describe('writeback-cold', before, after, 'bd_stat: 0 0 4 -> 0 0 6\ncryod_written_kb=4', 'completed')[1]
        self.assertIn('counters disagree', body)
        self.assertNotIn('Disk writes', body)

    def test_recompression_and_cache(self):
        self.assertIn(f'{RED}">+4.2 MiB', describe('recompress-run',{'zram_used':128},{'zram_used':64},
                                                     'ZRAM RAM increase: 4.25 MiB','completed')[1])
        self.assertIn(f'{GREEN}">−512 B', describe('recompress-run',{}, {}, 'compressed/allocated bytes: 8 1024 -> 4 512','completed')[1])
        self.assertIn(f'{GREEN}">+1 MiB', describe('drop-caches',{}, {},
                                                    'MemAvailable:=2048KiB Cached:=0KiB\nMemAvailable:=3072KiB Cached:=0KiB','completed')[1])
        self.assertIn('unchanged',describe('recompress-run', {'zram_used':8}, {'zram_used':8}, '', 'completed')[1])

    def test_gpu_quota_and_allocator(self):
        self.assertIn('2 GiB /', describe('gpu-report',{}, {'vram_used':2**31,'vram_total':2**33},'', 'completed')[1].replace('</font>',''))
        self.assertIn('256 B', describe('gpu-evict',{'card':'A','vram_used':2048},{'card':'A','vram_used':256},
                                         'AMDGPU VRAM eviction completed (used before: 512 / 2048 bytes)','completed')[1])
        self.assertIn('No comparable', describe('gpu-evict',{'card':'A','vram_used':2048},{'card':'B','vram_used':2},'', 'completed')[1])
        self.assertIn('8 GiB',describe('writeback-quota-reset',{}, {}, 'zram writeback quota reset: 0 MiB charged, 8192 MiB available','completed')[1])
        self.assertIn('tier 3',describe('recompress-cycle',{}, {},'Selected tier3','completed')[1])
        with patch('os.sysconf', return_value=4096):
            self.assertIn('8 KiB', describe('compact-zram',{}, {},'zram0 RAM: 1 MiB → 1 MiB; allocator freed 2 pages (8 KiB)','completed')[1])
        self.assertIn('+3',describe('compact-memory',{'chunks':2},{'chunks':5},'', 'completed')[1])

    def test_untrusted_output_and_counter_reset(self):
        _, body = describe('writeback-all', {'written':600}, {'written':5},
                           '\x1b[31mmemory-tool: <img src=x> failed & blocked\x1b[0m', 'failed')
        self.assertIn('&lt;img src=x&gt; failed &amp; blocked', body)
        self.assertNotIn('Disk writes', body)
        self.assertNotIn('\x1b', body)
        self.assertIn('No comparable', describe('compact-memory',{}, {},'', 'cancelled')[1])

    def test_snapshots(self):
        with tempfile.TemporaryDirectory() as name, patch.object(memory_results,'ZRAM',Path(name)), \
                patch.object(memory_results,'PROC',Path(name)), patch.object(memory_results,'DRM',Path(name)), \
                patch('os.sysconf',return_value=4096):
            r=Path(name)
            self.assertEqual(snapshot('writeback-idle'),{})
            (r/'bd_stat').write_text('39 13 67\n')
            (r/'mm_stat').write_text('0 1 256 3 4 5 777 7\n')
            self.assertEqual(snapshot('writeback-cold'),{'written':67*4096,'zram_used':256})
            self.assertEqual(snapshot('compact-zram'),{'zram_used':256,'pages_compacted':777})
            (r/'buddyinfo').write_text('Node 0, zone Normal 1 2 3 4 5 6 7 8 9 2 4\n')
            self.assertEqual(snapshot('compact-memory'),{'chunks':10})
            (r/'meminfo').write_text('MemAvailable: 500 kB\nCached: 69 kB\nSReclaimable: 11 kB\n')
            self.assertEqual(snapshot('drop-caches'),{'available':500*1024,'cached':80*1024})
            dev=r/'card1/device'
            dev.mkdir(parents=True)
            (dev/'vendor').write_text('0x1002')
            (dev/'gpu_busy_percent').write_text('7')
            (dev/'mem_info_vram_used').write_text('321')
            self.assertEqual(snapshot('gpu-evict'),{'vram_used':321,'card':str(dev)})


if __name__ == '__main__':
    unittest.main()
