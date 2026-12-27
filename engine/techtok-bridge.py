#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""techtok-bridge.py - Local loopback UI bridge for Tech-Tok on Sailfish OS.

Connects the Tech-Tok Qt 5.15 Wayland compositor bottom bar, native search bar,
and native Sailfish OS Maliit keyboard (jolla-keyboard) with the isolated
Chromium view. Binds strictly to 127.0.0.1.
"""

from __future__ import annotations

import atexit
import http.server
import importlib.util
import json
import os
import subprocess
import sys
import threading
import time
import urllib.parse
from pathlib import Path
from typing import Any, Dict, List, Optional

TECH_APP_ID = "tech.tok.com.pl"
APP_NAME = "harbour-tech-tok"
DEFAULT_PORT = 19451
DATA_DIR = Path.home() / ".local" / "share" / APP_NAME
SETTINGS_FILE = DATA_DIR / "settings.json"
CHANNEL_FILE = DATA_DIR / "update_channel"

START_PAGE_URLS = {
    "foryou": "https://www.tiktok.com/foryou",
    "following": "https://www.tiktok.com/following",
    "explore": "https://www.tiktok.com/explore",
}


def build_tiktok_search_url(query: str) -> str:
    """Build a safe TikTok web search URL from a user query."""
    cleaned = " ".join(str(query or "").split()).strip()
    if not cleaned:
        return START_PAGE_URLS["foryou"]
    if cleaned.startswith("https://") or cleaned.startswith("http://"):
        parsed = urllib.parse.urlparse(cleaned)
        host = (parsed.hostname or "").lower()
        if host == "tiktok.com" or host.endswith(".tiktok.com"):
            return cleaned
    if cleaned.startswith("@") and len(cleaned) > 1 and " " not in cleaned:
        handle = urllib.parse.quote(cleaned[1:], safe="._-")
        return f"https://www.tiktok.com/@{handle}"
    return "https://www.tiktok.com/search?q=" + urllib.parse.quote_plus(cleaned)


def resolve_start_url(start_page: str = "foryou") -> str:
    key = str(start_page or "foryou").strip().lower()
    return START_PAGE_URLS.get(key, START_PAGE_URLS["foryou"])


def _load_maliit_bridge(
    on_text: Any,
    on_key: Any,
    on_area: Any,
    on_hide: Any,
) -> Optional[Any]:
    here = Path(__file__).resolve().parent
    mod_path = here / "techtok-maliit-im.py"
    if not mod_path.is_file():
        return None
    try:
        spec = importlib.util.spec_from_file_location("techtok_maliit_im", str(mod_path))
        if spec is None or spec.loader is None:
            return None
        mod = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(mod)
        return mod.SailfishMaliitBridge(on_text, on_key, on_area, on_hide)
    except Exception:
        return None


def _copy_to_clipboard(text: str) -> bool:
    val = str(text or "")
    if not val:
        return False
    for cmd in (["wl-copy"], ["xclip", "-selection", "clipboard"]):
        try:
            proc = subprocess.run(cmd, input=val.encode("utf-8"), timeout=2, check=False)
            if proc.returncode == 0:
                return True
        except Exception:
            pass
    try:
        clip_file = DATA_DIR / "last_copied_url.txt"
        DATA_DIR.mkdir(parents=True, exist_ok=True)
        clip_file.write_text(val, encoding="utf-8")
        return True
    except OSError:
        return False


class TechTokBridgeState:
    """Thread-safe state shared between QML compositor and UX extension."""

    def __init__(self, initial_url: str) -> None:
        self._lock = threading.Lock()
        self._cond = threading.Condition(self._lock)
        self._cmd_cond = threading.Condition(self._lock)
        self.url: str = initial_url or START_PAGE_URLS["foryou"]
        self.title: str = "Tech-Tok"
        self.can_go_back: bool = False
        self.can_go_forward: bool = False
        self.raise_seq: int = 0
        self.ui_ver: int = 1
        self.focus: Dict[str, Any] = {
            "ok": True,
            "focused": False,
            "placeholder": "",
            "isPassword": False,
        }
        self._commands: List[Dict[str, Any]] = []
        self._im_seq: int = 0
        self._im_events: List[Dict[str, Any]] = []
        self._im_area: Dict[str, int] = {"x": 0, "y": 0, "width": 0, "height": 0}
        self._im_visible: bool = False
        self._im_target: str = "none"
        self.maliit: Optional[Any] = None

    def attach_maliit(self) -> None:
        self.maliit = _load_maliit_bridge(
            on_text=self._on_im_text,
            on_key=self._on_im_key,
            on_area=self._on_im_area,
            on_hide=self._on_im_hide,
        )

    def _bump_ui_locked(self) -> None:
        self.ui_ver += 1
        self._cond.notify_all()

    def _enqueue_cmd_locked(self, cmd: Dict[str, Any]) -> None:
        self._commands.append(cmd)
        if len(self._commands) > 64:
            self._commands = self._commands[-64:]
        self._cmd_cond.notify_all()

    def enqueue_command(self, cmd: Dict[str, Any]) -> None:
        with self._lock:
            self._enqueue_cmd_locked(cmd)

    def poll_commands(self, timeout: float = 15.0) -> List[Dict[str, Any]]:
        deadline = time.monotonic() + max(0.2, min(25.0, timeout))
        with self._lock:
            while not self._commands:
                rem = deadline - time.monotonic()
                if rem <= 0:
                    return []
                self._cmd_cond.wait(timeout=rem)
            out = list(self._commands)
            self._commands.clear()
            return out

    def update_page_state(self, data: Dict[str, Any]) -> None:
        with self._lock:
            changed = False
            for src, attr in (("url", "url"), ("title", "title")):
                if src in data and isinstance(data[src], str) and data[src]:
                    if getattr(self, attr) != data[src]:
                        setattr(self, attr, data[src])
                        changed = True
            for src, attr in (("canGoBack", "can_go_back"), ("canGoForward", "can_go_forward")):
                if src in data:
                    val = bool(data[src])
                    if getattr(self, attr) != val:
                        setattr(self, attr, val)
                        changed = True
            if changed:
                self._bump_ui_locked()

    def update_focus(self, data: Dict[str, Any]) -> None:
        with self._lock:
            nxt = {
                "ok": True,
                "focused": bool(data.get("focused", False)),
                "placeholder": str(data.get("placeholder") or "")[:80],
                "isPassword": bool(data.get("isPassword", False)),
            }
            if nxt != self.focus:
                self.focus = nxt
                self._bump_ui_locked()

    def bump_raise(self) -> int:
        with self._lock:
            self.raise_seq += 1
            self._bump_ui_locked()
            return self.raise_seq

    def _on_im_text(self, backspaces: int, text: str) -> None:
        with self._lock:
            target = self._im_target
            if target == "web":
                if backspaces > 0:
                    self._enqueue_cmd_locked({"op": "backspace", "count": int(backspaces)})
                if text:
                    self._enqueue_cmd_locked({"op": "type", "text": str(text)})
            else:
                self._im_seq += 1
                self._im_events.append({
                    "seq": self._im_seq,
                    "op": "text",
                    "backspaces": int(backspaces),
                    "text": str(text),
                })
                if len(self._im_events) > 64:
                    self._im_events = self._im_events[-64:]
                self._bump_ui_locked()

    def _on_im_key(self, key_name: str) -> None:
        with self._lock:
            target = self._im_target
            if target == "web":
                if key_name == "Backspace":
                    self._enqueue_cmd_locked({"op": "backspace", "count": 1})
                elif key_name == "Enter":
                    self._enqueue_cmd_locked({"op": "enter"})
                elif key_name == "Tab":
                    self._enqueue_cmd_locked({"op": "tab"})
            else:
                self._im_seq += 1
                self._im_events.append({
                    "seq": self._im_seq,
                    "op": "key",
                    "key": str(key_name),
                })
                if len(self._im_events) > 64:
                    self._im_events = self._im_events[-64:]
                self._bump_ui_locked()

    def _on_im_area(self, x: int, y: int, w: int, h: int) -> None:
        with self._lock:
            self._im_area = {"x": int(x), "y": int(y), "width": int(w), "height": int(h)}
            self._im_visible = int(h) > 0
            self._bump_ui_locked()

    def _on_im_hide(self) -> None:
        with self._lock:
            self._im_visible = False
            self._im_area = {"x": 0, "y": 0, "width": 0, "height": 0}
            self._im_target = "none"
            self._im_seq += 1
            self._im_events.append({"seq": self._im_seq, "op": "hide"})
            if len(self._im_events) > 64:
                self._im_events = self._im_events[-64:]
            self._bump_ui_locked()

    def show_im(self, target: str, mode: str, text: str) -> Dict[str, Any]:
        clean_target = "web" if target == "web" else "qml"
        with self._lock:
            self._im_target = clean_target
        if self.maliit is None:
            return {"ok": True, "available": False}
        return self.maliit.show(target=clean_target, mode=mode, surrounding_text=text)

    def hide_im(self) -> Dict[str, Any]:
        with self._lock:
            self._im_target = "none"
            self._im_visible = False
            self._im_area = {"x": 0, "y": 0, "width": 0, "height": 0}
            self._bump_ui_locked()
        if self.maliit is None:
            return {"ok": True, "available": False}
        return self.maliit.hide()

    def snapshot_locked(self) -> Dict[str, Any]:
        avail = bool(self.maliit and self.maliit.available)
        return {
            "ok": True,
            "ver": self.ui_ver,
            "state": {
                "ok": True,
                "url": self.url,
                "title": self.title,
                "canGoBack": self.can_go_back,
                "canGoForward": self.can_go_forward,
                "raiseSeq": self.raise_seq,
            },
            "focus": dict(self.focus),
            "im": {
                "ok": True,
                "available": avail,
                "visible": self._im_visible,
                "height": self._im_area["height"],
                "events": list(self._im_events[-20:]),
            },
        }

    def wait_ui_snapshot(self, since: int, timeout: float = 15.0) -> Dict[str, Any]:
        deadline = time.monotonic() + max(0.2, min(25.0, timeout))
        with self._lock:
            while self.ui_ver <= since:
                rem = deadline - time.monotonic()
                if rem <= 0:
                    break
                self._cond.wait(timeout=rem)
            return self.snapshot_locked()


def make_handler(state: TechTokBridgeState) -> Any:
    class Handler(http.server.BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.1"

        def log_message(self, fmt: str, *args: Any) -> None:
            return

        def _send_json(self, code: int, payload: Dict[str, Any]) -> None:
            body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            try:
                self.wfile.write(body)
            except BrokenPipeError:
                pass

        def _read_json(self) -> Dict[str, Any]:
            try:
                clen = int(self.headers.get("Content-Length") or "0")
            except ValueError:
                clen = 0
            if clen <= 0 or clen > 262144:
                return {}
            try:
                raw = self.rfile.read(clen)
                data = json.loads(raw.decode("utf-8", "replace"))
                return data if isinstance(data, dict) else {}
            except Exception:
                return {}

        def do_GET(self) -> None:
            parsed = urllib.parse.urlparse(self.path)
            qs = urllib.parse.parse_qs(parsed.query)

            if parsed.path == "/state":
                with state._lock:
                    snap = state.snapshot_locked()["state"]
                self._send_json(200, snap)
                return

            if parsed.path == "/ui/events":
                try:
                    since = int((qs.get("since") or ["0"])[0])
                except ValueError:
                    since = 0
                snap = state.wait_ui_snapshot(since=since, timeout=15.0)
                self._send_json(200, snap)
                return

            if parsed.path == "/ext/poll":
                cmds = state.poll_commands(timeout=15.0)
                self._send_json(200, {"ok": True, "commands": cmds})
                return

            self._send_json(404, {"ok": False, "error": "not_found"})

        def do_POST(self) -> None:
            parsed = urllib.parse.urlparse(self.path)
            body = self._read_json()

            if parsed.path == "/ext/state":
                state.update_page_state(body)
                self._send_json(200, {"ok": True})
                return

            if parsed.path == "/ext/focus":
                state.update_focus(body)
                self._send_json(200, {"ok": True})
                return

            if parsed.path == "/navigate":
                url = str(body.get("url") or "").strip()
                if url:
                    state.enqueue_command({"op": "navigate", "url": url})
                self._send_json(200, {"ok": True, "url": url})
                return

            if parsed.path == "/search":
                q = str(body.get("query") or "").strip()
                target = build_tiktok_search_url(q)
                state.enqueue_command({"op": "navigate", "url": target})
                self._send_json(200, {"ok": True, "url": target})
                return

            if parsed.path == "/back":
                state.enqueue_command({"op": "back"})
                self._send_json(200, {"ok": True})
                return

            if parsed.path == "/reload":
                state.enqueue_command({"op": "reload"})
                self._send_json(200, {"ok": True})
                return

            if parsed.path == "/blur":
                state.enqueue_command({"op": "blur"})
                state.update_focus({"focused": False})
                self._send_json(200, {"ok": True})
                return

            if parsed.path == "/raise":
                seq = state.bump_raise()
                self._send_json(200, {"ok": True, "raiseSeq": seq})
                return

            if parsed.path == "/copy-url":
                with state._lock:
                    cur_url = state.url
                ok = _copy_to_clipboard(str(body.get("url") or cur_url))
                self._send_json(200, {"ok": ok, "url": cur_url})
                return

            if parsed.path == "/im/show":
                res = state.show_im(
                    target=str(body.get("target") or "qml"),
                    mode=str(body.get("mode") or "text"),
                    text=str(body.get("text") or ""),
                )
                self._send_json(200, res)
                return

            if parsed.path == "/im/hide":
                res = state.hide_im()
                self._send_json(200, res)
                return

            self._send_json(404, {"ok": False, "error": "not_found"})

    return Handler


def main() -> int:
    port = int(sys.argv[1]) if len(sys.argv) > 1 else DEFAULT_PORT
    initial_url = sys.argv[2] if len(sys.argv) > 2 else START_PAGE_URLS["foryou"]

    state = TechTokBridgeState(initial_url=initial_url)
    state.attach_maliit()
    atexit.register(lambda: state.maliit.close() if state.maliit else None)

    server = http.server.ThreadingHTTPServer(("127.0.0.1", port), make_handler(state))
    server.daemon_threads = True
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
