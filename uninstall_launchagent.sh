#!/usr/bin/env bash
set -euo pipefail

LABEL="ba.vaktija.menubar"
TARGET_PLIST="${HOME}/Library/LaunchAgents/${LABEL}.plist"
GUI_DOMAIN="gui/$(id -u)"

launchctl bootout "${GUI_DOMAIN}/${LABEL}" >/dev/null 2>&1 || true
pkill -x "VaktijaMenuBar" >/dev/null 2>&1 || true

if [[ -f "${TARGET_PLIST}" ]]; then
    rm -f "${TARGET_PLIST}"
    echo "✅ LaunchAgent je uklonjen: ${TARGET_PLIST}"
else
    echo "ℹ️  LaunchAgent nije bio instaliran."
fi
