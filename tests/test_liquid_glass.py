#!/usr/bin/env python3
"""Regression tests for Liquid Glass compositor presets, shader assets, and shell contracts."""
import json
import re
import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SHELL = REPO / "dots/.config/quickshell/ii"
EFFECTS = runpy.run_path(str(REPO / "dots/.local/bin/desktop-effects"))
EFFECTS["profile_path"].__globals__["ANIM_DIR"] = (
    REPO / "dots/.config/hypr/custom/animations"
)


class LiquidGlassTests(unittest.TestCase):
    def test_liquid_glass_preset_generates_valid_hyprland_acrylic_lua(self):
        settings = EFFECTS["validate"](EFFECTS["preset_settings"]("liquid_glass"))
        self.assertEqual(settings["blur_variant"], "acrylic")
        self.assertTrue(settings["blur"])
        self.assertTrue(settings["live_blur"])
        # Hyprland 0.57 omits the lens shape on the transformed-window blur path.
        self.assertFalse(settings["wobble"])
        self.assertFalse(settings["motion"])
        self.assertGreaterEqual(settings["acrylic_clarity"], 75)
        self.assertGreaterEqual(settings["acrylic_refraction"], 36)
        lua = EFFECTS["render"](settings)
        self.assertIn('variant="acrylic"', lua)
        self.assertIn("wobble={enabled=false", lua)
        self.assertIn("desktop_shell_glass", lua)
        self.assertIn("ignore_alpha=0.01", lua)
        self.assertIn("quickshell:(bar|verticalBar|", lua)
        with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False) as tmp:
            tmp.write(lua)
            path = Path(tmp.name)
        try:
            res = subprocess.run(
                ["Hyprland", "--verify-config", "-c", str(path)],
                capture_output=True,
                text=True,
                timeout=10,
            )
            self.assertEqual(res.returncode, 0, res.stdout + res.stderr)
        finally:
            path.unlink(missing_ok=True)

    def test_old_acrylic_values_and_other_materials(self):
        previous = dict(acrylic_bulb=36, acrylic_refraction=42, acrylic_clarity=60,
                        acrylic_aberration=12, acrylic_tint_alpha=6, popup_opacity=68,
                        panel_opacity=80, wobble=True, motion=True)
        custom = EFFECTS["validate"](EFFECTS["normalize"](previous | {"blur_variant": "acrylic"}))
        self.assertEqual({k: custom[k] for k in previous}, previous)
        self.assertIn("refraction=42,clarity=0.6", EFFECTS["render"](custom))
        self.assertIn("xray=false", EFFECTS["render"](custom | {"live_blur": False}))
        classic = EFFECTS["render"](custom | {"blur_variant": "kawase", "live_blur": False})
        self.assertIn("ignore_alpha=0.06", classic)
        self.assertIn("xray=true", classic)

    def test_ios_liquid_glass_profile_and_aether_fusion_validate_in_hyprland(self):
        profiles = EFFECTS["animation_profiles"]()
        by_val = {p["value"]: p["displayName"] for p in profiles}
        self.assertEqual(by_val.get("ios_liquid_glass.lua"), "iOS Liquid Glass")
        self.assertIn("aether_fusion.lua", by_val)
        for profile_name in ("ios_liquid_glass.lua", "aether_fusion.lua"):
            for tempo, bounce in ((100, 0), (130, 26)):
                settings = EFFECTS["validate"](
                    EFFECTS["preset_settings"]("liquid_glass")
                    | {
                        "motion_source": "profile",
                        "animation_profile": profile_name,
                        "profile_tempo": tempo,
                        "profile_bounce": bounce,
                    }
                )
                lua = EFFECTS["render"](settings)
                with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False) as tmp:
                    tmp.write(lua)
                    path = Path(tmp.name)
                try:
                    res = subprocess.run(
                        ["Hyprland", "--verify-config", "-c", str(path)],
                        capture_output=True,
                        text=True,
                        timeout=10,
                    )
                    self.assertEqual(res.returncode, 0, f"{profile_name} ({tempo},{bounce}): {res.stdout}{res.stderr}")
                finally:
                    path.unlink(missing_ok=True)

    def test_blur_variant_validation_rejects_unknown_and_accepts_known(self):
        for variant in ("kawase", "acrylic", "haze", "prism", "frost", "water"):
            s = EFFECTS["validate"](EFFECTS["normalize"]({"blur_variant": variant}))
            self.assertEqual(s["blur_variant"], variant)
        with self.assertRaises(ValueError):
            EFFECTS["validate"](EFFECTS["normalize"]({"blur_variant": "not_a_blur"}))

    def test_compiled_qsb_shaders_exist_and_are_nonempty(self):
        shader_dir = SHELL / "modules/common/widgets/shaders"
        for name in (
            "liquid_glass.vert",
            "liquid_glass.vert.qsb",
            "liquid_glass.frag",
            "liquid_glass.frag.qsb",
        ):
            p = shader_dir / name
            self.assertTrue(p.is_file() and p.stat().st_size > 64, f"Missing or empty {p}")

    def test_bar_backgrounds_and_frameless_lenses_and_legibility_shadows(self):
        for rel in (
            "modules/ii/bar/BarContent.qml",
            "modules/ii/verticalBar/VerticalBarContent.qml",
        ):
            text = (SHELL / rel).read_text()
            self.assertIn("id: barBackground\n        visible: Config.options.bar.showBackground", text, rel)
            self.assertIn("framelessGlassPills", text, rel)
            self.assertIn("MultiEffect", text, rel)
        bg_text = (SHELL / "modules/ii/bar/BarGroup.qml").read_text()
        self.assertIn("framelessGlass", bg_text)
        self.assertIn("MultiEffect", bg_text)
        for rel in (
            "modules/ii/bar/Bar.qml",
            "modules/ii/verticalBar/VerticalBar.qml",
        ):
            text = (SHELL / rel).read_text()
            self.assertIn("BackgroundEffect.blurRegion:", text, rel)
            self.assertIn("Appearance.liquidGlass.enabled", text, rel)

    def test_liquid_glass_settings_have_master_switch_sliders_and_gated_subcontrols(self):
        text = (SHELL / "modules/settings/SettingsCatalog.js").read_text()
        entries = json.loads(re.search(r"var entries = (.*?);\n", text, re.S)[1])
        by_path = {e["path"]: e for e in entries}
        self.assertIn("appearance.liquidGlass.enable", by_path)
        for sub in (
            "appearance.liquidGlass.style",
            "appearance.liquidGlass.tintOpacity",
            "appearance.liquidGlass.intensity",
            "appearance.liquidGlass.dispersion",
            "appearance.liquidGlass.pointerGlint",
            "appearance.liquidGlass.adaptiveContrast",
        ):
            self.assertIn(sub, by_path)
            self.assertIn(["appearance.liquidGlass.enable", True], by_path[sub].get("when", []))
        for slider_path in (
            "appearance.liquidGlass.tintOpacity",
            "appearance.liquidGlass.intensity",
            "appearance.liquidGlass.dispersion",
        ):
            self.assertTrue(by_path[slider_path].get("slider"), slider_path)


if __name__ == "__main__":
    unittest.main()
