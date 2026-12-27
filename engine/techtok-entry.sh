#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# techtok-entry.sh - Sailfish OS entrypoint for Tech-Tok (harbour-tech-tok)
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
DATA_DIR="${HOME}/.local/share/harbour-tech-tok"
ROOTFS="${HOME}/.local/share/harbour-tech-web/engine/rootfs"
LOG_FILE="${DATA_DIR}/engine_last.log"

mkdir -p "$DATA_DIR"

if [ "${1:-}" = "--setup" ] || ( [ ! -x "${ROOTFS}/usr/bin/chromium" ] && [ ! -x "${ROOTFS}/usr/lib/chromium/chromium" ] ); then
    exec sailfish-qml harbour-tech-tok
fi

URL="${1:-}"
if [ -n "$URL" ]; then
    exec sh "${SCRIPT_DIR}/techtok-launch.sh" --url "$URL" >>"$LOG_FILE" 2>&1
else
    exec sh "${SCRIPT_DIR}/techtok-launch.sh" >>"$LOG_FILE" 2>&1
fi
