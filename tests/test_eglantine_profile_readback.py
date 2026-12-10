import importlib.util
from pathlib import Path
import unittest


script = Path(__file__).resolve().parents[1] / "dots/.config/quickshell/ii/scripts/eglantine-profile-panel.py"
spec = importlib.util.spec_from_file_location("eglantine_panel", script)
panel = importlib.util.module_from_spec(spec)
spec.loader.exec_module(panel)


class EglantineReadback(unittest.TestCase):
    def test_displays_effective_value_when_a_different_owner_adjusts_the_kernel(self):
        lines = panel.control_lines({
            "min_ttl_ms": {"effective": "1000", "selected": "0", "ownerChanged": True},
            "compaction_proactiveness": {"effective": "0", "selected": "0", "ownerChanged": False},
            "/app.slice/eglantine-runtime-123456789abc.scope": {"effective": None, "selected": "200"},
        })
        self.assertIn("1000 ms · profile target 0 ms", lines[0])
        self.assertIn("yielded", lines[0])
        self.assertEqual(lines[1], "Proactive compaction · 0")
        self.assertIn("unavailable · profile target 200", lines[2])
