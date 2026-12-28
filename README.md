<p align="center">
  <img src="icons/harbour-tech-tok-512.png" alt="Tech-Tok Icon" width="128" />
</p>

<h1 align="center">Tech-Tok (Alpha)</h1>

<p align="center">
  <strong>Dedicated TikTok Client for Sailfish OS — Alpha Test Channel</strong><br/>
  Isolated Chromium Wayland Session &bull; Native Sailfish OS Keyboard (Maliit) &bull; Dedicated Bottom Navigation &amp; Search &bull; Unified TechApps Settings
</p>

> **Alpha Channel Notice (`v0.1.0-alpha.2`):** This repository hosts early test builds and critical engineering work for **Tech-Tok**. For verified stable releases, see [ihusky02/Tech-Tok](https://github.com/ihusky02/Tech-Tok).

> [!IMPORTANT]
> ### Critical Fixes in `v0.1.0-alpha.2` — Background Chromium & Battery Drain Prevention
> - **Guaranteed Clean Window Shutdown (`hostWin.onClosing`):** Added an explicit `onClosing` handler in `techtok-compositor.qml` that sends `sendClose()` to Chromium and exits cleanly via `Qt.quit()`, preventing hidden background sessions after closing the app cover in Sailfish OS Lipstick.
> - **Zero-Polling Compositor Exit Watcher & Full Mount-Namespace Process Teardown (`techtok-launch.sh`):** Added a zero-polling compositor-exit trigger and complete per-session mount-namespace (`unshare -m` / `/proc/<pid>/ns/mnt`) cleanup (`SIGTERM` with 2 s graceful profile flush -> `SIGKILL`), ensuring **100% of Chromium processes** (browser, renderers, zygote, GPU, AudioService, and reparented `chrome_crashpad_handler`) terminate immediately on exit with zero background battery drain.
> - **GPU Crash-Fallback Guard:** Prevented early-exit GPU fallback from relaunching Chromium after the compositor has already exited.

<p align="center">
  <img src="screenshots/tech-tok-main.png" alt="Tech-Tok main view and bottom navigation bar on Sailfish OS" width="280" />
  &nbsp;&nbsp;&nbsp;
  <img src="screenshots/tech-tok-sailfish-setup.png" alt="Tech-Tok Silica setup screen sharing the Tech-Web Chromium runtime" width="280" />
</p>

---

## Overview

Part of the **Tech Suite** family for Sailfish OS alongside **Tech-Web**, **Tech-Music**, **Tech-Calendar**, and **Tech-Message**, **Tech-Tok** (`harbour-tech-tok`, App ID `tech.tok.com.pl`) is a standalone, touch-friendly TikTok client built specifically for Sailfish OS smartphones.

Instead of duplicating hundreds of megabytes of browser binaries on your phone, Tech-Tok safely reuses **Tech-Web**'s already-installed Chromium rootfs in read-only mode while keeping its own strictly isolated user profile, Wayland socket (`wayland-techtok`), and dedicated TikTok interface.

## Key Features

- **Dedicated TikTok App Shell:** Launches directly from the Sailfish OS App Grid with its own Tech Suite neon globe icon, dark vertical shell, and a clean 5-button bottom navigation bar (**For You**, **Following**, **Search**, **Profile**, and **More**).
- **Working Search & Direct Login:** Uses TikTok's full web interface in a phone-tailored vertical viewport so search (`Search` button for keywords or `@creator`), direct e-mail/phone login, and OAuth login (Facebook, Google, Apple) work inside the app without broken Android app-store redirects.
- **Native Sailfish OS Keyboard (Maliit):** Integrates directly with Sailfish OS's native Jolla keyboard (`jolla-keyboard`) over asynchronous Maliit P2P D-Bus for both the native Search overlay and web inputs (login forms, OAuth popups, and comments).
- **Zero Extra Engine Footprint & Full Profile Isolation:** Shares the read-only Chromium runtime from Tech-Web while storing all Tech-Tok session data, cache, and preferences separately under `~/.local/share/harbour-tech-tok/`.
- **Unified Sailfish OS Settings (`Settings → System → TechApps`):** Automatically registers a drop-in **Tech-Tok** settings page inside Sailfish OS System Settings with options for startup feed (`For You`, `Following`, `Explore`), start muted, Stable/Alpha update channel, cache cleanup (preserving login), and one-tap profile reset.
- **Complete Clean Uninstaller ([`uninstall.sh`](uninstall.sh)):** One-command clean removal of all Tech-Tok system files, TechApps plugin, Wayland sockets, and isolated TikTok profile/cookies/cache (leaving Tech-Web's shared Chromium engine untouched), with an optional `--keep-data` mode.

## Release Channels

- **Stable (`Tech-Tok`):** Verified, tested stable releases land in [ihusky02/Tech-Tok](https://github.com/ihusky02/Tech-Tok).
- **Alpha (`Tech-Tok-alpha`):** Early test builds and active development updates are published in [ihusky02/Tech-Tok-alpha](https://github.com/ihusky02/Tech-Tok-alpha).

## Requirements

- Sailfish OS (`aarch64`, tested on Fairphone 5)
- **Tech-Web** installed with its Chromium engine downloaded (`~/.local/share/harbour-tech-web/engine/rootfs`)
- Qt 5.15 Wayland compositor packages from **Sailfish OS:Chum** (`opt-qt5-qtwayland`, `opt-qt5-qtdeclarative-tools`)

## Installation on Sailfish OS

Install directly on your Sailfish OS phone:
```bash
git clone https://github.com/ihusky02/Tech-Tok-alpha.git
cd Tech-Tok-alpha
devel-su sh install.sh
```

Or deploy from a computer over SSH:
```bash
git clone https://github.com/ihusky02/Tech-Tok-alpha.git
cd Tech-Tok-alpha
sh install.sh defaultuser@192.168.2.15
```

## Complete Uninstall (`uninstall.sh`)

Every installation includes a built-in clean uninstaller ([`uninstall.sh`](uninstall.sh)) installed to `/usr/share/harbour-tech-tok/uninstall.sh`. By default it stops running Tech-Tok processes and removes **everything** — system files, launcher symlink, desktop entries, icons, the TechApps Settings plugin (plus the shared TechApps hub if no other TechApps remain), and all per-user TikTok session data, cookies, settings, and cache (`~/.local/share/harbour-tech-tok`, `~/.config/*`, `~/.cache/*`). Tech-Web's shared Chromium engine is left untouched.

```bash
# Complete clean uninstall directly on Sailfish OS (removes app + all user session/profile/cache):
devel-su sh /usr/share/harbour-tech-tok/uninstall.sh

# Or from the cloned repository (local or remote over SSH):
devel-su sh uninstall.sh
sh uninstall.sh defaultuser@192.168.2.15

# Remove only system files while preserving your TikTok login session and settings:
devel-su sh /usr/share/harbour-tech-tok/uninstall.sh --keep-data
```

## Built with AI & Vibe Coding

**Tech-Tok** is developed through human-guided vibe coding with **Antigravity (Google DeepMind)** and tested live on real Sailfish OS hardware (Fairphone 5).

## License

Licensed under **GPL-3.0-or-later** — see [`LICENSE`](LICENSE).
