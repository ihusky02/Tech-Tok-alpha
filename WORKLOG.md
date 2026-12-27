# Tech-Tok Worklog

## 2026-12-27 — Initial Release (`v0.1.0-alpha.1`)

- Registered `Tech-Tok` (`tech.tok.com.pl` / `harbour-tech-tok`) in the Tech Suite app family.
- Built isolated Chromium Ozone-Wayland launcher (`engine/techtok-launch.sh`) reusing Tech-Web's installed Chromium rootfs read-only with a dedicated profile (`~/.local/share/harbour-tech-tok/profile`) and isolated Wayland socket (`wayland-techtok`).
- Built dedicated Qt 5.15 Wayland compositor (`engine/techtok-compositor.qml`) with a TikTok-style bottom navigation bar (`For You`, `Following`, native `Search` overlay, `Profile`, `More`), exact 1:1 `destinationSize` touch mapping, and `fixSubsurfaces()` handling.
- Integrated native Sailfish OS Maliit keyboard (`engine/techtok-maliit-im.py` + `engine/techtok-bridge.py` + `engine/techtok-ux-ext/`) across TikTok and OAuth login domains (Facebook, Google, Apple).
- Created Tech Suite–matched neon wireframe globe app icons (`86, 108, 128, 172, 512` px).
- Added native Sailfish OS Silica setup screen (`qml/pages/SetupPage.qml`) and drop-in **Settings → System → TechApps → Tech-Tok** plugin (`techapps-settings/plugin/50-tech-tok.json`).
- Added unit test suite (`tests/test_techtok.py`, 8/8 passing) and verified live on Fairphone 5 running Sailfish OS.
