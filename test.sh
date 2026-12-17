#!/usr/bin/env bash
# Floating Camera — MIT License. See LICENSE.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "▶  Building tests…"
swiftc -O \
    -target "$(uname -m)-apple-macos14.0" \
    -framework AppKit \
    -framework AVFoundation \
    -framework QuartzCore \
    -framework ApplicationServices \
    "$ROOT/Sources/AppSettings.swift" \
    "$ROOT/Sources/Localization.swift" \
    "$ROOT/Sources/AndroidDevice.swift" \
    "$ROOT/Sources/Adb.swift" \
    "$ROOT/Sources/ScrcpyServer.swift" \
    "$ROOT/Sources/H264Stream.swift" \
    "$ROOT/Sources/AndroidManager.swift" \
    "$ROOT/Sources/AndroidInstructions.swift" \
    "$ROOT/Sources/ShapeGeometry.swift" \
    "$ROOT/Sources/OverlayGeometry.swift" \
    "$ROOT/Sources/OverlayView.swift" \
    "$ROOT/Sources/OverlayWindowController.swift" \
    "$ROOT/Sources/ScreenOverlays.swift" \
    "$ROOT/Sources/AboutWindow.swift" \
    "$ROOT/Sources/Version.swift" \
    "$ROOT/Sources/Updater.swift" \
    "$ROOT/Tests/Main.swift" \
    -o "$TMP/floatingcam-tests"

"$TMP/floatingcam-tests"
