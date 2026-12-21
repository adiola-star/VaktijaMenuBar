#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_BIN="/Applications/VaktijaMenuBar.app/Contents/MacOS/VaktijaMenuBar"
LABEL="ba.vaktija.menubar"
TEMPLATE="${SCRIPT_DIR}/launchagent/${LABEL}.plist"
TARGET_DIR="${HOME}/Library/LaunchAgents"
TARGET_PLIST="${TARGET_DIR}/${LABEL}.plist"
GUI_DOMAIN="gui/$(id -u)"

if [[ ! -x "${APP_BIN}" ]]; then
    echo "❌ Aplikacija nije pronađena na lokaciji /Applications/VaktijaMenuBar.app."
    echo "   Prvo pokrenite: ./build_app.sh --install"
    exit 1
fi

mkdir -p "${TARGET_DIR}" "${HOME}/Library/Logs"

# Zamijeni __HOME__ stvarnom putanjom korisnika (launchd ne proširuje ~ niti $HOME)
sed "s|__HOME__|${HOME}|g" "${TEMPLATE}" > "${TARGET_PLIST}"
chmod 644 "${TARGET_PLIST}"

# Zaustavi prethodnu instancu ako već postoji
launchctl bootout "${GUI_DOMAIN}/${LABEL}" >/dev/null 2>&1 || true
pkill -x "VaktijaMenuBar" >/dev/null 2>&1 || true

# Registruj i odmah pokreni LaunchAgent
launchctl bootstrap "${GUI_DOMAIN}" "${TARGET_PLIST}"
launchctl enable "${GUI_DOMAIN}/${LABEL}"

echo "✅ LaunchAgent je instaliran i pokrenut: ${TARGET_PLIST}"
echo "   VaktijaMenuBar će se sada automatski pokretati pri svakom prijavljivanju na Mac."
