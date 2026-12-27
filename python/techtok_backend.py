#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""techtok_backend.py - PyOtherSide backend for Tech-Tok Sailfish OS Silica setup/launcher UI."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
from pathlib import Path
from typing import Any, Dict

TECH_APP_ID = "tech.tok.com.pl"
APP_NAME = "harbour-tech-tok"
DATA_DIR = Path.home() / ".local" / "share" / APP_NAME
SETTINGS_FILE = DATA_DIR / "settings.json"
TECHWEB_ROOTFS = Path.home() / ".local" / "share" / "harbour-tech-web" / "engine" / "rootfs"
SYS_DIR = Path("/usr/share") / APP_NAME


def _read_version() -> str:
    for p in (DATA_DIR / "runtime" / "VERSION", SYS_DIR / "VERSION", Path(__file__).resolve().parent.parent / "VERSION"):
        try:
            if p.is_file():
                v = p.read_text(encoding="utf-8").strip()
                if v:
                    return v
        except OSError:
            pass
    return "0.1.0"


def engine_ready() -> bool:
    return (TECHWEB_ROOTFS / "usr" / "bin" / "chromium").is_file() or (
        TECHWEB_ROOTFS / "usr" / "lib" / "chromium" / "chromium"
    ).is_file()


def get_status() -> Dict[str, Any]:
    return {
        "ok": True,
        "appId": TECH_APP_ID,
        "version": _read_version(),
        "engineReady": engine_ready(),
        "profileExists": (DATA_DIR / "profile" / "Default").is_dir(),
    }


def launch_techtok(url: str = "") -> Dict[str, Any]:
    if not engine_ready():
        return {"ok": False, "error": "engine_missing"}
    launcher = SYS_DIR / "engine" / "techtok-launch.sh"
    if not launcher.is_file():
        launcher = Path(__file__).resolve().parent.parent / "engine" / "techtok-launch.sh"
    cmd = ["sh", str(launcher)]
    if url:
        cmd.extend(["--url", str(url)])
    try:
        subprocess.Popen(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        return {"ok": True}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}


def open_techweb() -> Dict[str, Any]:
    entry = Path("/usr/share/harbour-tech-web/engine/techweb-entry.sh")
    cmd = ["sh", str(entry)] if entry.is_file() else ["sailfish-qml", "harbour-tech-web"]
    try:
        subprocess.Popen(
            cmd,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        return {"ok": True}
    except Exception as exc:
        return {"ok": False, "error": str(exc)}
