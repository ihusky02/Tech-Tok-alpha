#!/usr/bin/env python3
"""Unit tests for Tech-Tok (harbour-tech-tok / tech.tok.com.pl)."""

from __future__ import annotations

import importlib.util
import json
import os
import py_compile
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def _load_mod(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, str(path))
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


class TestTechTokBridge(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.bridge = _load_mod("techtok_bridge", ROOT / "engine" / "techtok-bridge.py")

    def test_app_id(self) -> None:
        self.assertEqual(self.bridge.TECH_APP_ID, "tech.tok.com.pl")

    def test_search_url_builder(self) -> None:
        self.assertEqual(
            self.bridge.build_tiktok_search_url("sailfish os"),
            "https://www.tiktok.com/search?q=sailfish+os",
        )
        self.assertEqual(
            self.bridge.build_tiktok_search_url("@fairphone"),
            "https://www.tiktok.com/@fairphone",
        )
        self.assertEqual(
            self.bridge.build_tiktok_search_url("https://www.tiktok.com/@user/video/123"),
            "https://www.tiktok.com/@user/video/123",
        )
        self.assertEqual(
            self.bridge.build_tiktok_search_url("   "),
            "https://www.tiktok.com/foryou",
        )

    def test_bridge_state_commands_and_im(self) -> None:
        st = self.bridge.TechTokBridgeState("https://www.tiktok.com/foryou")
        st.enqueue_command({"op": "navigate", "url": "https://www.tiktok.com/following"})
        cmds = st.poll_commands(timeout=0.5)
        self.assertEqual(len(cmds), 1)
        self.assertEqual(cmds[0]["op"], "navigate")

        st.update_page_state({"url": "https://www.tiktok.com/following", "title": "Following"})
        snap = st.wait_ui_snapshot(since=0, timeout=0.3)
        self.assertTrue(snap["ok"])
        self.assertEqual(snap["state"]["url"], "https://www.tiktok.com/following")

        # QML search keyboard event
        st._im_target = "qml"
        st._on_im_text(0, "kot")
        st._on_im_key("Enter")
        snap2 = st.wait_ui_snapshot(since=0, timeout=0.3)
        ops = [e["op"] for e in snap2["im"]["events"]]
        self.assertIn("text", ops)
        self.assertIn("key", ops)

        # Web input keyboard event routes to extension command queue
        st._im_target = "web"
        st._on_im_text(1, "a")
        web_cmds = st.poll_commands(timeout=0.5)
        self.assertEqual([c["op"] for c in web_cmds], ["backspace", "type"])


class TestTechTokSettingsHelper(unittest.TestCase):
    def test_settings_roundtrip_and_cache(self) -> None:
        helper = _load_mod(
            "techtok_settings_helper",
            ROOT / "techapps-settings" / "plugin" / "techtok_settings_helper.py",
        )
        with tempfile.TemporaryDirectory() as td:
            base = Path(td)
            helper.TT_DATA = base
            helper.TT_SETTINGS = base / "settings.json"
            helper.TT_CHANNEL = base / "update_channel"
            helper.TT_PROFILE = base / "profile"
            helper.TT_SYS = ROOT

            cfg = helper.get_settings()
            self.assertEqual(cfg["startPage"], "foryou")
            self.assertFalse(cfg["startMuted"])
            expected_ch = "alpha" if "-alpha" in cfg["version"].lower() else "stable"
            self.assertEqual(cfg["updateChannel"], expected_ch)

            updated = helper.save_settings({
                "startPage": "following",
                "startMuted": True,
                "updateChannel": "stable",
            })
            self.assertEqual(updated["startPage"], "following")
            self.assertTrue(updated["startMuted"])
            self.assertEqual(updated["updateChannel"], "stable")

            updated_alpha = helper.save_settings({"updateChannel": "alpha"})
            self.assertEqual(updated_alpha["updateChannel"], "alpha")

            summ = helper.get_summary()
            self.assertIn("Alpha", summ["summary"])

            cache_dir = base / "profile" / "Default" / "Cache"
            cache_dir.mkdir(parents=True, exist_ok=True)
            (cache_dir / "blob").write_bytes(b"0" * 1024)
            res = helper.clear_cache()
            self.assertTrue(res["ok"])
            self.assertFalse(cache_dir.exists())


class TestTechTokStaticIntegrity(unittest.TestCase):
    def test_json_and_manifest_privacy(self) -> None:
        mf = json.loads((ROOT / "engine" / "techtok-ux-ext" / "manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(mf["manifest_version"], 3)
        self.assertNotIn("cookies", mf.get("permissions", []))

        plugin = json.loads((ROOT / "techapps-settings" / "plugin" / "50-tech-tok.json").read_text(encoding="utf-8"))
        self.assertEqual(plugin["appId"], "tech.tok.com.pl")
        self.assertEqual(plugin["package"], "harbour-tech-tok")
        self.assertEqual(plugin["order"], 50)

    def test_python_and_shell_syntax(self) -> None:
        for py_file in ROOT.rglob("*.py"):
            py_compile.compile(str(py_file), doraise=True)
        for sh_file in ROOT.rglob("*.sh"):
            proc = subprocess.run(["sh", "-n", str(sh_file)], capture_output=True, text=True)
            self.assertEqual(proc.returncode, 0, f"{sh_file}: {proc.stderr}")

    def test_qml_brace_balance(self) -> None:
        for qml_file in ROOT.rglob("*.qml"):
            text = qml_file.read_text(encoding="utf-8")
            self.assertEqual(text.count("{"), text.count("}"), f"Unbalanced braces in {qml_file}")
            self.assertEqual(text.count("("), text.count(")"), f"Unbalanced parens in {qml_file}")

    def test_icons_exist(self) -> None:
        for sz in (86, 108, 128, 172, 512):
            icon = ROOT / "icons" / f"harbour-tech-tok-{sz}.png"
            self.assertTrue(icon.is_file(), f"Missing icon {icon}")
            self.assertTrue(icon.read_bytes().startswith(b"\x89PNG\r\n\x1a\n"))


if __name__ == "__main__":
    unittest.main()
