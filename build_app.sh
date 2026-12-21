#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_NAME="VaktijaMenuBar"
BUNDLE_ID="ba.vaktija.menubar"
BUILD_DIR="${SCRIPT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/${APP_NAME}.app"
ZIP_PATH="${BUILD_DIR}/${APP_NAME}.zip"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

if ! xcode-select -p >/dev/null 2>&1; then
    echo "❌ Xcode Command Line Tools nisu instalirani na ovom Macu."
    echo "   Pokrenite u Terminalu:"
    echo "     xcode-select --install"
    echo "   Nakon instalacije ponovo pokrenite: ./build_app.sh"
    exit 1
fi

SOURCES=(
    "${SCRIPT_DIR}/Sources/Models.swift"
    "${SCRIPT_DIR}/Sources/IslamicUtilities.swift"
    "${SCRIPT_DIR}/Sources/LocalizationManager.swift"
    "${SCRIPT_DIR}/Sources/VaktijaAPIService.swift"
    "${SCRIPT_DIR}/Sources/AlAdhanAPIService.swift"
    "${SCRIPT_DIR}/Sources/AutoLocationService.swift"
    "${SCRIPT_DIR}/Sources/CacheManager.swift"
    "${SCRIPT_DIR}/Sources/PrayerScheduleEngine.swift"
    "${SCRIPT_DIR}/Sources/NotificationManager.swift"
    "${SCRIPT_DIR}/Sources/VaktijaPopoverView.swift"
    "${SCRIPT_DIR}/Sources/AppDelegate.swift"
    "${SCRIPT_DIR}/Sources/main.swift"
)

COMMON_FLAGS=(
    -O
    -swift-version 5
    -framework AppKit
    -framework Foundation
    -framework SwiftUI
    -framework Combine
    -framework ServiceManagement
    -framework UserNotifications
)

rm -rf "${APP_BUNDLE}" "${ZIP_PATH}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

ARM64_BIN="${BUILD_DIR}/${APP_NAME}-arm64"
X86_64_BIN="${BUILD_DIR}/${APP_NAME}-x86_64"

echo "🔨 Kompajliram ${APP_NAME} (arm64 — Apple Silicon)..."
swiftc "${COMMON_FLAGS[@]}" -target arm64-apple-macosx12.0 "${SOURCES[@]}" -o "${ARM64_BIN}"

echo "🔨 Kompajliram ${APP_NAME} (x86_64 — Intel)..."
swiftc "${COMMON_FLAGS[@]}" -target x86_64-apple-macosx12.0 "${SOURCES[@]}" -o "${X86_64_BIN}"

echo "🔗 Spajam Universal Binary (lipo: arm64 + x86_64)..."
lipo -create -output "${MACOS_DIR}/${APP_NAME}" "${ARM64_BIN}" "${X86_64_BIN}"
rm -f "${ARM64_BIN}" "${X86_64_BIN}"
lipo -info "${MACOS_DIR}/${APP_NAME}"

cp "${SCRIPT_DIR}/Info.plist" "${CONTENTS_DIR}/Info.plist"
printf "APPL????" > "${CONTENTS_DIR}/PkgInfo"

# Ugradi sistemske blage zvukove u .app Resources radi 100% pouzdane reprodukcije kroz Notification Center
for sound_file in Tink.aiff Glass.aiff; do
    if [[ -f "/System/Library/Sounds/${sound_file}" ]]; then
        cp "/System/Library/Sounds/${sound_file}" "${RESOURCES_DIR}/${sound_file}"
    fi
done

echo "🔏 Potpisujem Universal .app paket (ad-hoc potpis za macOS notifikacije)..."
codesign --force --deep --sign - --identifier "${BUNDLE_ID}" "${APP_BUNDLE}"

echo "🗜️  Kreiram distribucijski paket: ${ZIP_PATH}..."
ditto -c -k --keepParent "${APP_BUNDLE}" "${ZIP_PATH}"

echo "✅ Aplikacija je uspješno spakovana:"
echo "   • App (Universal): ${APP_BUNDLE}"
echo "   • ZIP za slanje:   ${ZIP_PATH}"

INSTALL_FLAG=false
for arg in "$@"; do
    case "${arg}" in
        --install)
            INSTALL_FLAG=true
            ;;
        --zip)
            # ZIP se već automatski kreira iznad
            ;;
    esac
done

if [[ "${INSTALL_FLAG}" == "true" ]]; then
    DEST="/Applications/${APP_NAME}.app"
    echo "📦 Kopiram u ${DEST}..."
    pkill -x "${APP_NAME}" >/dev/null 2>&1 || true
    rm -rf "${DEST}"
    cp -R "${APP_BUNDLE}" "${DEST}"
    echo "✅ Instalirano u ${DEST}"
    echo "🚀 Pokretanje: open \"${DEST}\""
else
    echo ""
    echo "Sljedeći koraci:"
    echo "  • Testiranje:  open \"${APP_BUNDLE}\""
    echo "  • Instalacija: ./build_app.sh --install"
fi
