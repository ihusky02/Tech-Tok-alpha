#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# techtok-launch.sh - Isolated Chromium Ozone-Wayland launcher for Tech-Tok on Sailfish OS
#
# Reuses Tech-Web's installed Chromium rootfs read-only while maintaining a
# strictly isolated Tech-Tok user profile, Wayland socket, and local UI bridge.
set -eu

PATH="/usr/sbin:/sbin:${PATH}"
export PATH

UNSHARE_RUN_ARGS="-U -r -m"
if unshare -U -c --keep-caps -m true >/dev/null 2>&1; then
    UNSHARE_RUN_ARGS="-U -c --keep-caps -m"
elif unshare -U -r --map-auto -m true >/dev/null 2>&1; then
    UNSHARE_RUN_ARGS="-U -r --map-auto -m"
fi

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
DATA_DIR="${HOME}/.local/share/harbour-tech-tok"
TECHWEB_DATA="${HOME}/.local/share/harbour-tech-web"
ROOTFS="${TECHWEB_DATA}/engine/rootfs"
PROFILE_JSON="${TECHWEB_DATA}/gpu_profile.json"
SETTINGS_JSON="${DATA_DIR}/settings.json"
USER_DATA_HOST="${DATA_DIR}/profile"
LOG_FILE="${DATA_DIR}/engine_last.log"
BRIDGE_PORT=19451
SOCK_NAME="wayland-techtok"
HOST_XDG_RT="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
PID_FILE="${DATA_DIR}/run-techtok.pids"
NS_FILE="${DATA_DIR}/run-techtok.mntns"
COMP_QML="${DATA_DIR}/comp-techtok.qml"

URL=""
URL_EXPLICIT="false"
GPU_MODE="auto"

while [ $# -gt 0 ]; do
    case "$1" in
        --url) URL="${2:-}"; URL_EXPLICIT="true"; shift 2 ;;
        --gpu) GPU_MODE="${2:-auto}"; shift 2 ;;
        *)     shift ;;
    esac
done

mkdir -p "$DATA_DIR" "$USER_DATA_HOST"

if [ -z "${WAYLAND_DISPLAY:-}" ]; then
    if [ -S /run/display/wayland-0 ]; then
        WAYLAND_DISPLAY="../../display/wayland-0"
        export WAYLAND_DISPLAY
    elif [ -S "${HOST_XDG_RT}/wayland-0" ]; then
        WAYLAND_DISPLAY="wayland-0"
        export WAYLAND_DISPLAY
    fi
fi

if [ ! -x "${ROOTFS}/usr/bin/chromium" ] && [ ! -x "${ROOTFS}/usr/lib/chromium/chromium" ]; then
    echo "ERROR: Shared Chromium rootfs not found at ${ROOTFS}. Install engine in Tech-Web first." >&2
    exit 2
fi

# Read Tech-Tok user settings (startPage, startMuted)
START_MUTED="false"
DEFAULT_START_URL="https://www.tiktok.com/foryou"
eval "$(python3 - "$SETTINGS_JSON" << 'PY' 2>/dev/null || true
import json, os, shlex, sys
sfile = sys.argv[1]
urls = {
    "foryou": "https://www.tiktok.com/foryou",
    "following": "https://www.tiktok.com/following",
    "explore": "https://www.tiktok.com/explore",
}
start_url = urls["foryou"]
muted = False
if os.path.isfile(sfile):
    try:
        s = json.load(open(sfile, "r", encoding="utf-8"))
        sp = str(s.get("startPage") or "foryou").strip().lower()
        if sp in urls:
            start_url = urls[sp]
        muted = bool(s.get("startMuted", False))
    except Exception:
        pass
print(f"DEFAULT_START_URL={shlex.quote(start_url)}")
print(f"START_MUTED={'true' if muted else 'false'}")
PY
)"
if [ -z "$URL" ]; then
    URL="$DEFAULT_START_URL"
fi

# Detect Sailfish OS system language
eval "$(python3 - << 'PY'
import os, re, shlex

def detect_raw_locale():
    for var in ("LC_ALL", "LC_MESSAGES", "LANG", "LANGUAGE"):
        val = (os.environ.get(var) or "").strip()
        if val and val.lower() not in ("c", "posix", "c.utf-8", "c.utf8"):
            return val.split(":")[0].strip()
    for p in (os.path.expanduser("~/.config/locale.conf"), "/etc/locale.conf"):
        if os.path.isfile(p):
            try:
                for line in open(p, "r", encoding="utf-8", errors="ignore"):
                    line = line.strip()
                    for key in ("LC_ALL=", "LC_MESSAGES=", "LANG="):
                        if line.startswith(key):
                            val = line.split("=", 1)[1].strip().strip('"').strip("'")
                            if val and val.lower() not in ("c", "posix", "c.utf-8", "c.utf8"):
                                return val
            except OSError:
                pass
    return "en_US.UTF-8"

raw = detect_raw_locale()
base = re.split(r"[.@]", raw)[0]
parts = re.split(r"[_-]", base)
lang = (parts[0].lower() if parts and parts[0].isalpha() else "en")
region = (parts[1].upper() if len(parts) > 1 and len(parts[1]) == 2 and parts[1].isalpha() else "")
bcp47 = f"{lang}-{region}" if region else lang
posix_loc = f"{lang}_{region}.UTF-8" if region else f"{lang}.UTF-8"
langs = []
for item in (bcp47, lang, "en-US", "en"):
    if item and item not in langs:
        langs.append(item)
print(f"RESOLVED_UI_LANG={shlex.quote(lang)}")
print(f"RESOLVED_BCP47={shlex.quote(bcp47)}")
print(f"RESOLVED_ACCEPT_LANGS={shlex.quote(','.join(langs))}")
print(f"RESOLVED_POSIX_LOCALE={shlex.quote(posix_loc)}")
print(f"RESOLVED_LANGUAGE_ENV={shlex.quote(':'.join([f'{lang}_{region}' if region else lang, lang, 'en_US', 'en']))}")
PY
)"

# Read GPU/screen profile from Tech-Web's detected hardware profile if available
eval "$(python3 - "$PROFILE_JSON" "$GPU_MODE" << 'PY'
import json, os, shlex, sys
pfile, gpu_arg = sys.argv[1:3]
cfg = {}
if os.path.isfile(pfile):
    try:
        cfg = json.load(open(pfile, "r", encoding="utf-8"))
    except Exception:
        cfg = {}
gpu = gpu_arg if gpu_arg and gpu_arg != "auto" else cfg.get("effectiveMode", "safe_gles")
scale = float(cfg.get("scaleFactor", 3.0) or 3.0)
w = int(cfg.get("screenWidth", 1224) or 1224)
h = int(cfg.get("screenHeight", 2700) or 2700)
ui_scale = max(1, min(4, int(round(scale))))
render_scale = 2 if ui_scale >= 2 else 1
dip_w = max(500, int(round(w / ui_scale)))
vp_px = max(240 * ui_scale, h - 56 * ui_scale)
dip_h = max(480, int(round(vp_px * (dip_w / max(1, w)))))
ram_mb = int(cfg.get("ramTotalMb", 4096))
js_heap = 512 if ram_mb < 3500 else 768
print(f"RESOLVED_GPU={shlex.quote(gpu)}")
print(f"RESOLVED_UI_SCALE={ui_scale}")
print(f"RESOLVED_RENDER_SCALE={render_scale}")
print(f"RESOLVED_W={dip_w}")
print(f"RESOLVED_H={dip_h}")
print(f"JS_HEAP_MB={js_heap}")
PY
)"

# Sync host DNS
rm -f "${ROOTFS}/etc/resolv.conf" 2>/dev/null || true
cp -L /etc/resolv.conf "${ROOTFS}/etc/resolv.conf" 2>/dev/null || true

# Prepare Tech-Tok UX extension (only layout CSS, focus reporting, and navigation commands)
EXT_DIR="${DATA_DIR}/ext-ux"
if [ -d "${SCRIPT_DIR}/techtok-ux-ext" ]; then
    rm -rf "$EXT_DIR"
    mkdir -p "$EXT_DIR"
    cp -r "${SCRIPT_DIR}/techtok-ux-ext/"* "$EXT_DIR/"
    printf 'const TECHTOK_BRIDGE_URL = "http://127.0.0.1:%s";\n' "$BRIDGE_PORT" > "${EXT_DIR}/config.js"
    python3 - "${EXT_DIR}" "${USER_DATA_HOST}" << 'PY' 2>/dev/null || true
import hashlib, os, shutil, sys
ext_dir, prof_dir = sys.argv[1:3]
h = hashlib.sha256()
for fname in sorted(os.listdir(ext_dir)):
    fpath = os.path.join(ext_dir, fname)
    if os.path.isfile(fpath):
        h.update(fname.encode("utf-8"))
        h.update(open(fpath, "rb").read())
sig = h.hexdigest()
sig_file = os.path.join(prof_dir, ".techtok_ext_sig")
prev = open(sig_file, "r", encoding="utf-8").read().strip() if os.path.isfile(sig_file) else ""
if sig != prev:
    sw_dir = os.path.join(prof_dir, "Default", "Service Worker")
    for sub in ("ScriptCache", "Database"):
        p = os.path.join(sw_dir, sub)
        if os.path.isdir(p):
            shutil.rmtree(p, ignore_errors=True)
    with open(sig_file, "w", encoding="utf-8") as fh:
        fh.write(sig + "\n")
PY
fi

kill_chromium_tree() {
    target_pid="${1:-}"
    ns_path="${2:-$NS_FILE}"
    python3 - "$target_pid" "$ns_path" << 'PY' 2>/dev/null || true
import os, signal, sys, time

raw_pid = sys.argv[1].strip() if len(sys.argv) > 1 else ""
ns_file = sys.argv[2].strip() if len(sys.argv) > 2 else ""
root_pid = int(raw_pid) if raw_pid.isdigit() else 0
my_uid = os.getuid()
me = os.getpid()

try:
    self_ns = os.readlink(f"/proc/{me}/ns/mnt")
except OSError:
    self_ns = ""

target_ns = ""
if root_pid > 0:
    try:
        ns = os.readlink(f"/proc/{root_pid}/ns/mnt")
        if ns and ns != self_ns:
            target_ns = ns
    except OSError:
        pass
if not target_ns and ns_file and os.path.isfile(ns_file):
    try:
        ns = open(ns_file, "r", encoding="utf-8").read().strip()
        if ns and ns != self_ns:
            target_ns = ns
    except OSError:
        pass

def collect_targets():
    found = set()
    parent_map = {}
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        pid = int(entry)
        if pid == me:
            continue
        try:
            if os.stat(f"/proc/{pid}").st_uid != my_uid:
                continue
        except OSError:
            continue
        if target_ns:
            try:
                if os.readlink(f"/proc/{pid}/ns/mnt") == target_ns:
                    found.add(pid)
            except OSError:
                pass
        if root_pid > 0:
            try:
                for line in open(f"/proc/{pid}/status", "r", encoding="utf-8", errors="ignore"):
                    if line.startswith("PPid:"):
                        parent_map[pid] = int(line.split()[1])
                        break
            except OSError:
                pass
    if root_pid > 0:
        if os.path.isdir(f"/proc/{root_pid}"):
            found.add(root_pid)
        children_of = {}
        for p, pp in parent_map.items():
            children_of.setdefault(pp, []).append(p)
        stack = [root_pid]
        while stack:
            cur = stack.pop()
            for ch in children_of.get(cur, ()):
                if ch not in found:
                    found.add(ch)
                    stack.append(ch)
    return found

targets = collect_targets()
if not targets:
    sys.exit(0)

if root_pid in targets:
    try:
        os.kill(root_pid, signal.SIGTERM)
    except OSError:
        pass
for pid in list(targets):
    if pid != root_pid:
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass

deadline = time.monotonic() + 2.0
while time.monotonic() < deadline:
    if not collect_targets():
        sys.exit(0)
    time.sleep(0.1)

for pid in collect_targets():
    try:
        os.kill(pid, signal.SIGKILL)
    except OSError:
        pass
PY
}

# If Tech-Tok is already running, raise the active window without killing the session
if [ -f "$PID_FILE" ]; then
    ALIVE_COMP="$(sed -n '2p' "$PID_FILE" 2>/dev/null || true)"
    if [ -n "$ALIVE_COMP" ] && kill -0 "$ALIVE_COMP" 2>/dev/null && [ -S "${HOST_XDG_RT}/${SOCK_NAME}" ]; then
        REUSED="$(python3 - "$BRIDGE_PORT" "$URL" "$URL_EXPLICIT" << 'PY'
import json, sys, urllib.request
bport, url, explicit = int(sys.argv[1]), sys.argv[2], sys.argv[3] == "true"
base = f"http://127.0.0.1:{bport}"
try:
    st = json.loads(urllib.request.urlopen(f"{base}/state", timeout=1.5).read().decode())
    if not st.get("ok"):
        print("DEAD")
        sys.exit(0)
    req = urllib.request.Request(f"{base}/raise", data=b"{}", headers={"Content-Type": "application/json"}, method="POST")
    urllib.request.urlopen(req, timeout=1.5).read()
    if explicit and url:
        req2 = urllib.request.Request(f"{base}/navigate", data=json.dumps({"url": url}).encode(), headers={"Content-Type": "application/json"}, method="POST")
        urllib.request.urlopen(req2, timeout=1.5).read()
    print("REUSED")
except Exception:
    print("DEAD")
PY
        )"
        if [ "$REUSED" = "REUSED" ]; then
            exit 0
        fi
    fi

    OLD_CHROME="$(sed -n '4p' "$PID_FILE" 2>/dev/null || true)"
    kill_chromium_tree "$OLD_CHROME" "$NS_FILE"
    while IFS= read -r old_pid; do
        if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
            kill "$old_pid" 2>/dev/null || true
        fi
    done < "$PID_FILE"
    sleep 0.4
    while IFS= read -r old_pid; do
        if [ -n "$old_pid" ] && kill -0 "$old_pid" 2>/dev/null; then
            kill -9 "$old_pid" 2>/dev/null || true
        fi
    done < "$PID_FILE"
    rm -f "$PID_FILE" "$NS_FILE"
fi

rm -f "${USER_DATA_HOST}/SingletonLock" "${USER_DATA_HOST}/SingletonCookie" "${USER_DATA_HOST}/SingletonSocket" 2>/dev/null || true
rm -f "${HOST_XDG_RT}/${SOCK_NAME}" "${HOST_XDG_RT}/${SOCK_NAME}.lock" 2>/dev/null || true

COMPOSITOR_PID=""
COMP_WATCHER_PID=""
BRIDGE_PID=""
CHROME_PID=""
COMP_PID_TMP="${DATA_DIR}/.comp-pid-$$"
CLEANUP_DONE=0
LAUNCHER_PID="$$"

cleanup() {
    [ "$CLEANUP_DONE" = "1" ] && return 0
    CLEANUP_DONE=1
    trap - EXIT INT TERM HUP
    kill_chromium_tree "$CHROME_PID" "$NS_FILE"
    [ -n "$BRIDGE_PID" ] && kill "$BRIDGE_PID" 2>/dev/null || true
    [ -n "$COMPOSITOR_PID" ] && kill "$COMPOSITOR_PID" 2>/dev/null || true
    [ -n "$COMP_WATCHER_PID" ] && kill "$COMP_WATCHER_PID" 2>/dev/null || true
    rm -f "$COMP_PID_TMP" 2>/dev/null || true
    if [ -f "$PID_FILE" ] && grep -qx "$$" "$PID_FILE" 2>/dev/null; then
        rm -f "$PID_FILE" "$NS_FILE" "${HOST_XDG_RT}/${SOCK_NAME}" "${HOST_XDG_RT}/${SOCK_NAME}.lock" 2>/dev/null || true
    fi
}
trap cleanup EXIT
trap 'cleanup; exit 0' INT TERM HUP

# Start local UI & Maliit keyboard bridge
if [ -f "${SCRIPT_DIR}/techtok-bridge.py" ]; then
    XDG_RUNTIME_DIR="${HOST_XDG_RT}" \
    DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=${HOST_XDG_RT}/dbus/user_bus_socket}" \
        python3 "${SCRIPT_DIR}/techtok-bridge.py" "$BRIDGE_PORT" "$URL" >>"$LOG_FILE" 2>&1 &
    BRIDGE_PID=$!
fi

# Start Tech-Tok Wayland compositor
QML_VIEW_BIN="/opt/qt5/bin/qmlscene"
if [ -x /usr/bin/harbour-tech-tok-view ]; then
    QML_VIEW_BIN="/usr/bin/harbour-tech-tok-view"
elif [ -x /usr/bin/harbour-tech-web-view ]; then
    QML_VIEW_BIN="/usr/bin/harbour-tech-web-view"
fi

if [ -x "$QML_VIEW_BIN" ] && [ -f "${SCRIPT_DIR}/techtok-compositor.qml" ]; then
    python3 - "${SCRIPT_DIR}/techtok-compositor.qml" "$COMP_QML" "$SOCK_NAME" "$RESOLVED_UI_SCALE" "$RESOLVED_RENDER_SCALE" "$BRIDGE_PORT" "$RESOLVED_UI_LANG" "$URL" << 'PY'
import json, re, sys
src, dst, sock, scale, rscale, bport, ui_lang, url = sys.argv[1:9]
txt = open(src, "r", encoding="utf-8").read()
txt = txt.replace('socketName: "wayland-techtok"', f'socketName: {json.dumps(sock)}')
txt = txt.replace('property int uiScale: 3', f'property int uiScale: {int(scale)}')
txt = txt.replace('property int renderScale: 2', f'property int renderScale: {int(rscale)}')
txt = txt.replace('property int bridgePort: 19451', f'property int bridgePort: {int(bport)}')
txt = txt.replace('property string uiLang: "en"', f'property string uiLang: {json.dumps(ui_lang or "en")}')
txt = re.sub(r'property string initialUrl: "[^"]*"', f'property string initialUrl: {json.dumps(url)}', txt, count=1)
with open(dst, "w", encoding="utf-8") as f:
    f.write(txt)
PY

    OPT_QT5_QML="/opt/qt5/lib64/qt5/qml"
    [ -d "$OPT_QT5_QML" ] || OPT_QT5_QML="/opt/qt5/lib/qt5/qml"
    rm -f "$COMP_PID_TMP"
    (
        env -u QMLSCENE_DEVICE -u QT_QUICK_BACKEND -u QT_IM_MODULE \
            -u QT_WAYLAND_RESIZE_AFTER_SWAP -u QT_WAYLAND_COMPOSITOR_NO_THROTTLE \
            LD_LIBRARY_PATH="/opt/qt5/lib64:/opt/qt5/lib:${LD_LIBRARY_PATH:-}" \
            QML2_IMPORT_PATH="/opt/qt5/lib64/qt5/qml:/opt/qt5/lib/qt5/qml:/opt/qt5/qml" \
            QT_PLUGIN_PATH="/opt/qt5/lib64/qt5/plugins:/opt/qt5/lib/qt5/plugins:/opt/qt5/plugins" \
            QSG_RENDER_LOOP="basic" \
            QT_QPA_PLATFORM="wayland" \
            QT_WAYLAND_SHELL_INTEGRATION="wl-shell" \
            QT_WAYLAND_DISABLE_WINDOWDECORATION="1" \
            WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-../../display/wayland-0}" \
            "$QML_VIEW_BIN" \
                -I "$OPT_QT5_QML" \
                "$COMP_QML" \
                >>"$LOG_FILE" 2>&1 &
        c_pid=$!
        printf "%s\n" "$c_pid" > "$COMP_PID_TMP"
        wait "$c_pid" 2>/dev/null || true
        kill -TERM "$LAUNCHER_PID" 2>/dev/null || true
    ) &
    COMP_WATCHER_PID=$!
    i=0
    while [ "$i" -lt 100 ]; do
        if [ -s "$COMP_PID_TMP" ]; then
            COMPOSITOR_PID="$(cat "$COMP_PID_TMP" 2>/dev/null || true)"
            [ -n "$COMPOSITOR_PID" ] && break
        fi
        sleep 0.02
        i=$((i + 1))
    done
    rm -f "$COMP_PID_TMP" 2>/dev/null || true
    printf "%s\n%s\n%s\n" "$$" "$COMPOSITOR_PID" "$BRIDGE_PID" > "$PID_FILE"
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16; do
        [ -S "${HOST_XDG_RT}/${SOCK_NAME}" ] && break
        sleep 0.25
    done
fi

# Sync Chromium profile preferences (Accept-Language, 1.0x desktop zoom for full TikTok web UI, block external app schemes)
python3 - "$USER_DATA_HOST" "$RESOLVED_ACCEPT_LANGS" << 'PY'
import json, os, sys
prof_dir, accept_langs = sys.argv[1:3]
def_dir = os.path.join(prof_dir, "Default")
pref_path = os.path.join(def_dir, "Preferences")
try:
    os.makedirs(def_dir, exist_ok=True)
    data = {}
    if os.path.isfile(pref_path):
        data = json.load(open(pref_path, "r", encoding="utf-8"))
    if not isinstance(data, dict):
        data = {}
    intl = data.setdefault("intl", {})
    intl["accept_languages"] = accept_langs
    intl["selected_languages"] = accept_langs
    data.setdefault("bookmark_bar", {})["show_on_all_tabs"] = False
    data.setdefault("browser", {})["custom_chrome_frame"] = False
    data.setdefault("partition", {}).setdefault("default_zoom_level", {})["x"] = 0.0
    excl = data.setdefault("protocol_handler", {}).setdefault("excluded_schemes", {})
    for scheme in ("snssdk1233", "tiktok", "musically", "intent", "market"):
        excl[scheme] = True
    tmp = pref_path + ".tttmp"
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, separators=(",", ":"))
    os.replace(tmp, pref_path)
except Exception:
    pass
PY

run_chromium_once() {
    mode="$1"
    # Clean Desktop Chrome UA ensures TikTok serves its full web UI (search, login, feed, profile)
    # instead of redirecting to Android app-store deep links.
    ua_str="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

    USE_PIVOT=0
    command -v pivot_root >/dev/null 2>&1 && USE_PIVOT=1

    set -- \
        "--ozone-platform=wayland" \
        "--lang=${RESOLVED_BCP47}" \
        "--accept-lang=${RESOLVED_ACCEPT_LANGS}" \
        "--enable-features=UseOzonePlatform,OverlayScrollbar,MediaSessionService" \
        "--disable-features=Translate,OptimizationHints,MediaRouter,DialMediaRouteProvider,InterestFeedContentSuggestions,OnDeviceModel,SitePerProcess,IsolateOrigins" \
        "--process-per-site" \
        "--disable-background-networking" \
        "--disable-component-update" \
        "--disable-domain-reliability" \
        "--disable-sync" \
        "--disk-cache-size=67108864" \
        "--enable-smooth-scrolling" \
        "--num-raster-threads=4" \
        "--touch-events=enabled" \
        "--window-size=${RESOLVED_W},${RESOLVED_H}" \
        "--user-data-dir=/techtok-profile" \
        "--no-first-run" \
        "--no-default-browser-check" \
        "--disable-session-crashed-bubble" \
        "--hide-crash-restore-bubble" \
        "--disable-notifications" \
        "--autoplay-policy=no-user-gesture-required" \
        "--renderer-process-limit=2" \
        "--js-flags=--max-old-space-size=${JS_HEAP_MB}" \
        "--user-agent=${ua_str}" \
        "--class=harbour-tech-tok"

    [ "$START_MUTED" = "true" ] && set -- "$@" "--mute-audio"
    [ ! -w /dev/shm ] && set -- "$@" "--disable-dev-shm-usage"
    [ "$USE_PIVOT" -ne 1 ] && set -- "$@" "--no-sandbox"
    [ -f "${EXT_DIR}/manifest.json" ] && set -- "$@" "--load-extension=/techtok-ext"

    case "$mode" in
        accelerated)
            set -- "$@" "--use-gl=egl" "--enable-gpu-rasterization" "--enable-zero-copy" "--ignore-gpu-blocklist" "--enable-accelerated-video-decode"
            ;;
        safe_gles)
            set -- "$@" "--use-gl=angle" "--use-angle=gles-egl" "--disable-gpu-vsync" "--disable-zero-copy"
            ;;
        software|*)
            set -- "$@" "--disable-gpu" "--disable-gpu-compositing"
            ;;
    esac

    set -- "$@" "--kiosk" "${URL}"

    target_sock="${SOCK_NAME}"
    [ -S "${HOST_XDG_RT}/${SOCK_NAME}" ] || target_sock="wayland-0"

    unshare ${UNSHARE_RUN_ARGS} /bin/sh -c '
        set -e
        PATH=/usr/sbin:/sbin:/usr/bin:/bin
        ROOTFS="$1"; HOST_RT="$2"; PROF="$3"; SOCK="$4"; EXT="$5"; PIVOT="$6"; LOC_POSIX="$7"; LOC_ENV="$8"; shift 8
        mount --make-rprivate / 2>/dev/null || true
        mkdir -p "$ROOTFS/oldroot" "$ROOTFS/techtok-profile" "$ROOTFS/techtok-ext" "$ROOTFS/run/techtok-rt" "$ROOTFS/run/pulse"
        if [ "$PIVOT" = "1" ]; then
            mount --bind "$ROOTFS" "$ROOTFS"
        fi
        mount --rbind /proc "$ROOTFS/proc" 2>/dev/null || mount -t proc proc "$ROOTFS/proc" || true
        mount --rbind /sys "$ROOTFS/sys" 2>/dev/null || true
        mount --rbind /dev "$ROOTFS/dev" 2>/dev/null || true
        [ -d /tmp ] && mount --bind /tmp "$ROOTFS/tmp" 2>/dev/null || true
        mount --bind "$PROF" "$ROOTFS/techtok-profile"
        [ -d "$EXT" ] && mount --bind "$EXT" "$ROOTFS/techtok-ext"
        mount --bind "$HOST_RT" "$ROOTFS/run/techtok-rt"
        if [ -d /run/display ]; then
            mkdir -p "$ROOTFS/run/display"
            mount --bind /run/display "$ROOTFS/run/display" 2>/dev/null || true
        fi
        if [ -d /run/dbus ]; then
            mkdir -p "$ROOTFS/run/dbus"
            mount --bind /run/dbus "$ROOTFS/run/dbus" 2>/dev/null || true
        fi
        CHROMIUM_BIN="/usr/lib/chromium/chromium"
        [ -x "$ROOTFS$CHROMIUM_BIN" ] || CHROMIUM_BIN="/usr/bin/chromium"
        if [ "$PIVOT" = "1" ]; then
            cd "$ROOTFS"
            pivot_root . oldroot
            umount -l /oldroot 2>/dev/null || true
            exec /usr/bin/env -i \
                HOME=/techtok-profile \
                PATH=/usr/local/bin:/usr/bin:/bin \
                XDG_RUNTIME_DIR=/run/techtok-rt \
                WAYLAND_DISPLAY="$SOCK" \
                DBUS_SESSION_BUS_ADDRESS="unix:path=/run/techtok-rt/dbus/user_bus_socket" \
                PULSE_SERVER="unix:/run/techtok-rt/pulse/native" \
                LANG="$LOC_POSIX" \
                LC_MESSAGES="$LOC_POSIX" \
                LANGUAGE="$LOC_ENV" \
                "$CHROMIUM_BIN" "$@"
        else
            exec chroot "$ROOTFS" /usr/bin/env -i \
                HOME=/techtok-profile \
                PATH=/usr/local/bin:/usr/bin:/bin \
                XDG_RUNTIME_DIR=/run/techtok-rt \
                WAYLAND_DISPLAY="$SOCK" \
                DBUS_SESSION_BUS_ADDRESS="unix:path=/run/techtok-rt/dbus/user_bus_socket" \
                PULSE_SERVER="unix:/run/techtok-rt/pulse/native" \
                LANG="$LOC_POSIX" \
                LC_MESSAGES="$LOC_POSIX" \
                LANGUAGE="$LOC_ENV" \
                "$CHROMIUM_BIN" "$@"
        fi
    ' _ "$ROOTFS" "$HOST_XDG_RT" "$USER_DATA_HOST" "$target_sock" "$EXT_DIR" "$USE_PIVOT" "$RESOLVED_POSIX_LOCALE" "$RESOLVED_LANGUAGE_ENV" "$@" >>"$LOG_FILE" 2>&1 &
    CHROME_PID=$!
    printf "%s\n" "$CHROME_PID" >> "$PID_FILE"
    rm -f "$NS_FILE"
    (
        self_ns="$(readlink "/proc/${LAUNCHER_PID}/ns/mnt" 2>/dev/null || true)"
        n=0
        while [ "$n" -lt 40 ]; do
            c_ns="$(readlink "/proc/${CHROME_PID}/ns/mnt" 2>/dev/null || true)"
            if [ -n "$c_ns" ] && [ "$c_ns" != "$self_ns" ]; then
                printf "%s\n" "$c_ns" > "$NS_FILE"
                break
            fi
            kill -0 "$CHROME_PID" 2>/dev/null || break
            sleep 0.05
            n=$((n + 1))
        done
    ) &
    wait "$CHROME_PID"
    local_rc=$?
    kill_chromium_tree "$CHROME_PID" "$NS_FILE"
    CHROME_PID=""
    return "$local_rc"
}

START_TS="$(date +%s)"
set +e
run_chromium_once "$RESOLVED_GPU"
RC=$?
set -e
ELAPSED=$(( $(date +%s) - START_TS ))

if [ "$RC" -ne 0 ] && [ "$ELAPSED" -lt 6 ] && [ -n "$COMPOSITOR_PID" ] && kill -0 "$COMPOSITOR_PID" 2>/dev/null; then
    if [ "$RESOLVED_GPU" = "accelerated" ]; then
        run_chromium_once "safe_gles" || { [ -n "$COMPOSITOR_PID" ] && kill -0 "$COMPOSITOR_PID" 2>/dev/null && run_chromium_once "software"; }
    elif [ "$RESOLVED_GPU" = "safe_gles" ]; then
        run_chromium_once "software"
    fi
fi
