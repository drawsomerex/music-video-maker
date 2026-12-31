#!/bin/bash
# usage: assemble_app.sh <dir with built MusicVideoApp binary + resource bundles> <output .app path> [native|omlx]
set -euo pipefail
BIN="$1"; APP="$2"; FLAVOR="${3:-omlx}"; ROOT="$(cd "$(dirname "$0")/.." && pwd)"
VERSION="$(tr -d ' \n' < "$ROOT/VERSION" 2>/dev/null || echo 1.0.0)"
REPO="$(grep -E '^REPO=' "$ROOT/scripts/release.conf" 2>/dev/null | cut -d= -f2 | tr -d ' ')"
# the report relay's address: kept in scripts/release.local (not in git); release.conf is only a fallback
REPORT_URL="$(grep -E '^REPORT_URL=' "$ROOT/scripts/release.local" "$ROOT/scripts/release.conf" 2>/dev/null | cut -d= -f2- | tr -d ' ' | grep . | head -1 || true)"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MusicVideoApp" "$APP/Contents/MacOS/MusicVideoApp"
# Compiler-embedded source paths (from C++ __FILE__ in MLX) would reveal this Mac's user name; overwrite them with same-length filler.
python3 - "$APP/Contents/MacOS/MusicVideoApp" "$ROOT" "$HOME" <<'PY'
import sys
p, *needles = sys.argv[1:]
b = open(p, "rb").read()
for n in sorted(set(needles), key=len, reverse=True):
    n = n.encode(); b = b.replace(n, b"." * len(n))
open(p, "wb").write(b)
PY
cp "$ROOT/scripts/word_timing.py" "$APP/Contents/Resources/word_timing.py"
mkdir -p "$APP/Contents/Resources/Fonts" && cp "$ROOT"/Resources/Fonts/* "$APP/Contents/Resources/Fonts/"   # the New Design fonts (open licence, see the OFL files)
if [ -d "$ROOT/Resources/AmbientSounds" ]; then mkdir -p "$APP/Contents/Resources/AmbientSounds" && cp "$ROOT"/Resources/AmbientSounds/* "$APP/Contents/Resources/AmbientSounds/"; fi
if [ -d "$ROOT/Resources/StylePreviews" ]; then mkdir -p "$APP/Contents/Resources/StylePreviews" && cp "$ROOT"/Resources/StylePreviews/*.jpg "$APP/Contents/Resources/StylePreviews/"; fi
for b in "$BIN"/*.bundle; do [ -e "$b" ] && cp -R "$b" "$APP/Contents/Resources/"; done
if [ ! -f "$ROOT/AppIcon.icns" ]; then swift "$ROOT/scripts/make_icon.swift" /tmp/mv-AppIcon.iconset && iconutil -c icns /tmp/mv-AppIcon.iconset -o "$ROOT/AppIcon.icns"; fi
cp "$ROOT/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
 <key>CFBundleName</key><string>Music Video Maker</string>
 <key>CFBundleDisplayName</key><string>Music Video Maker</string>
 <key>CFBundleIdentifier</key><string>com.drawsomerex.musicvideomaker</string>
 <key>CFBundleExecutable</key><string>MusicVideoApp</string>
 <key>CFBundleIconFile</key><string>AppIcon</string>
 <key>CFBundlePackageType</key><string>APPL</string>
 <key>CFBundleShortVersionString</key><string>$VERSION</string>
 <key>CFBundleVersion</key><string>$VERSION</string>
 <key>MVFlavor</key><string>$FLAVOR</string>
 <key>MVUpdateRepo</key><string>$REPO</string>
 <key>MVReportURL</key><string>$REPORT_URL</string>
 <key>LSMinimumSystemVersion</key><string>14.0</string>
 <key>NSHighResolutionCapable</key><true/>
 <key>LSApplicationCategoryType</key><string>public.app-category.video</string>
 <key>NSMicrophoneUsageDescription</key><string>Music Video Maker uses the microphone or audio input when you record a playing song to transcribe its lyrics in real time.</string>
 <key>NSAudioCaptureUsageDescription</key><string>Music Video Maker captures system audio when you record a song playing on your Mac to transcribe its lyrics in real time.</string>
</dict></plist>
PLIST
# Ad-hoc signature (no paid certificate) with a FIXED designated requirement. macOS remembers permissions such as Screen & System Audio
# Recording by this requirement; the default ad-hoc one is the build's own hash, which changes with every update and silently drops the
# permission. Pinning it to the bundle identifier keeps the permission across updates.
codesign --force --deep --sign - -r='designated => identifier "com.drawsomerex.musicvideomaker"' --identifier com.drawsomerex.musicvideomaker "$APP" 2>/dev/null || true
