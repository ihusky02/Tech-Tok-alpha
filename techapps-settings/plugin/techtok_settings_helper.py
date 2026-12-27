#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""techtok_settings_helper.py - Drop-in TechApps Settings plugin helper for Tech-Tok."""

from __future__ import annotations

import json
import os
import shutil
from pathlib import Path
from typing import Any, Dict

TT_DATA = Path.home() / ".local" / "share" / "harbour-tech-tok"
TT_SETTINGS = TT_DATA / "settings.json"
TT_CHANNEL = TT_DATA / "update_channel"
TT_PROFILE = TT_DATA / "profile"
TT_SYS = Path("/usr/share/harbour-tech-tok")

VALID_START_PAGES = ("foryou", "following", "explore")


def _read_ver() -> str:
    for p in (TT_DATA / "runtime" / "VERSION", TT_SYS / "VERSION"):
        try:
            if p.is_file():
                v = p.read_text(encoding="utf-8").strip()
                if v:
                    return v
        except Exception:
            pass
    return "0.1.0"


def _read_channel() -> str:
    try:
        if TT_CHANNEL.is_file():
            v = TT_CHANNEL.read_text(encoding="utf-8").strip().lower()
            if v in ("stable", "alpha"):
                return v
    except Exception:
        pass
    if "-alpha" in _read_ver().lower():
        return "alpha"
    return "stable"


def _write_channel(channel: str) -> str:
    ch = "alpha" if str(channel).strip().lower() == "alpha" else "stable"
    TT_CHANNEL.parent.mkdir(parents=True, exist_ok=True)
    TT_CHANNEL.write_text(ch + "\n", encoding="utf-8")
    return ch


def _read_raw_settings() -> Dict[str, Any]:
    if TT_SETTINGS.is_file():
        try:
            data = json.loads(TT_SETTINGS.read_text(encoding="utf-8"))
            if isinstance(data, dict):
                return data
        except Exception:
            pass
    return {}


def _write_raw_settings(data: Dict[str, Any]) -> None:
    TT_SETTINGS.parent.mkdir(parents=True, exist_ok=True)
    tmp = TT_SETTINGS.with_suffix(".json.tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    os.replace(str(tmp), str(TT_SETTINGS))


def _dir_size_mb(root: Path) -> int:
    if not root.is_dir():
        return 0
    total = 0
    for dirpath, _dirnames, filenames in os.walk(root):
        for fn in filenames:
            try:
                total += os.path.getsize(os.path.join(dirpath, fn))
            except OSError:
                pass
    return int(round(total / (1024 * 1024)))


def get_settings() -> Dict[str, Any]:
    raw = _read_raw_settings()
    sp = str(raw.get("startPage") or "foryou").strip().lower()
    if sp not in VALID_START_PAGES:
        sp = "foryou"
    return {
        "ok": True,
        "version": _read_ver(),
        "startPage": sp,
        "startMuted": bool(raw.get("startMuted", False)),
        "updateChannel": _read_channel(),
        "profileSizeMb": _dir_size_mb(TT_PROFILE),
    }


def save_settings(patch: Dict[str, Any]) -> Dict[str, Any]:
    if isinstance(patch, dict):
        raw = _read_raw_settings()
        if "startPage" in patch:
            sp = str(patch["startPage"]).strip().lower()
            if sp in VALID_START_PAGES:
                raw["startPage"] = sp
        if "startMuted" in patch:
            raw["startMuted"] = bool(patch["startMuted"])
        _write_raw_settings(raw)
        if "updateChannel" in patch:
            _write_channel(str(patch["updateChannel"]))
    return get_settings()


def clear_cache() -> Dict[str, Any]:
    removed = 0
    for sub in ("Default/Cache", "Default/Code Cache", "Default/GPUCache", "GrShaderCache", "ShaderCache"):
        target = TT_PROFILE / sub
        if target.exists():
            try:
                shutil.rmtree(target)
                removed += 1
            except OSError:
                pass
    return {"ok": True, "removed": removed, "settings": get_settings()}


def reset_profile() -> Dict[str, Any]:
    if TT_PROFILE.exists():
        try:
            shutil.rmtree(TT_PROFILE)
        except OSError:
            pass
    return {"ok": True, "settings": get_settings()}


def get_summary() -> Dict[str, str]:
    st = get_settings()
    ch = "Alpha" if st["updateChannel"] == "alpha" else "Stable"
    return {
        "version": st["version"],
        "summary": f"TikTok • {ch}",
    }
