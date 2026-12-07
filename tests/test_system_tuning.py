"""Regression cases for the read-only scan and profile result reporting."""
import contextlib
import io
import json
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


BIN = Path(__file__).resolve().parents[1] / "dots/.local/bin"


class SystemTuningTest(unittest.TestCase):
    def test_stopped_audio_and_opt_in_catalog(self):
        scan = runpy.run_path(str(BIN / "tweaksctl"))["check_all_tweaks"]
        with patch("glob.glob", return_value=[]):
            data = scan()
        self.assertEqual(data["system"]["pipewireRt"], "PipeWire stopped")
        self.assertEqual(len(data["tweaks"]), 20)
        self.assertEqual(data["summary"]["recommendedMissing"], [])
        self.assertFalse(any(item["recommended"] for item in data["tweaks"]))
        storage = next(t for t in data["tweaks"] if t["id"] == "io_schedulers_udev")
        self.assertEqual(storage["status"], "info")
        self.assertFalse(storage["canApply"])

    def test_system_action_failure_record(self):
        main = runpy.run_path(str(BIN / "tweaksctl-apply"))["main"]
        with tempfile.TemporaryDirectory() as tmp:
            profile = Path(tmp) / "profile.conf"
            with patch.dict(main.__globals__, SYSCTL_GAMING=profile, require_root=lambda: None,
                            validate_user=lambda user: user), patch.object(sys, "argv", [
                                "tweaksctl-apply", "--user", "fixture", "--apply", "nmi_watchdog_off"
                            ]), patch("subprocess.run", side_effect=subprocess.CalledProcessError(1, "sysctl")), \
                    patch("syslog.syslog") as record, contextlib.redirect_stdout(io.StringIO()) as stdout:
                with self.assertRaises(SystemExit) as result:
                    main()
            self.assertEqual(result.exception.code, 1)
            self.assertFalse(json.loads(stdout.getvalue())["ok"])
            self.assertEqual(json.loads(record.call_args.args[0])["result"], "failed")

    def test_nofile_profile_keeps_soft_limit_untouched(self):
        mod = runpy.run_path(str(BIN / "tweaksctl-apply"))
        with tempfile.TemporaryDirectory() as tmp:
            limits = Path(tmp) / "90-dots-nofile.conf"
            with patch.dict(mod["apply_tweak"].__globals__, LIMITS_NOFILE=limits):
                res = mod["apply_tweak"]("gaming_limits_nofile", "fixture")
            self.assertTrue(res["ok"])
            txt = limits.read_text(encoding="utf-8")
            self.assertIn("* hard nofile 1048576", txt)
            self.assertNotIn("soft nofile", txt)

    def test_realtime_profile_does_not_add_legacy_audio_group(self):
        mod = runpy.run_path(str(BIN / "tweaksctl-apply"))
        added_groups = []
        with tempfile.TemporaryDirectory() as tmp:
            limits = Path(tmp) / "99-realtime-privileges.conf"
            with patch.dict(
                mod["apply_tweak"].__globals__,
                LIMITS_REALTIME=limits,
                add_user_to_group=lambda u, g: added_groups.append(g),
            ):
                res = mod["apply_tweak"]("realtime_audio_privileges", "fixture")
            self.assertTrue(res["ok"])
            self.assertEqual(added_groups, ["realtime"])
            self.assertIn("@realtime - rtprio 95", limits.read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
