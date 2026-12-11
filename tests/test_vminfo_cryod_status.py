import json
import os
from pathlib import Path
import runpy
import stat
import tempfile
import time
from types import SimpleNamespace
import unittest
from unittest.mock import patch


class CryodMemoryStatus(unittest.TestCase):
    def test_shortage_reports_the_observed_zone_or_the_general_threshold(self):
        dashboard = Path(__file__).resolve().parents[1] / "dots/.local/bin/vminfo"
        read = runpy.run_path(str(dashboard))["get_cryod_status"]
        cases = [
            (-195884, "Normal zone below its low watermark"),
            (0, "memory threshold reached"),
            (-1, "memory threshold reached"),
            (None, "memory threshold reached"),
            ("-195884", "memory threshold reached"),
        ]
        for runway, label in cases:
            with self.subTest(runway=runway), tempfile.TemporaryFile() as stream:
                native = dict(owner_pid=10, version="1", guard_stale=False, guard_inventory_ready=True,
                              effects_enabled=True, reason="shortage-without-stall", memavailable_kb=4844060)
                if runway is not None:
                    native["runway_kb"] = runway
                stream.write(json.dumps(dict(timestamp=time.time(), native=native)).encode())
                size = stream.tell()
                stream.seek(0)
                info = SimpleNamespace(st_mode=stat.S_IFREG | 0o600, st_uid=0, st_size=size)
                with patch("os.open", return_value=os.dup(stream.fileno())), patch("os.fstat", return_value=info), \
                        patch.dict(read.__globals__, read_process_identity=lambda pid: {"uid": 0}):
                    result = read()
                self.assertTrue(result["healthy"])
                self.assertEqual(result["detail"], f"{label} · no sustained stalls")
