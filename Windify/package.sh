#!/bin/bash
# Đóng gói Windify: build Release (arm64, tối ưu kích thước) -> ../dist/Windify.app và ../dist/Windify.zip.
# Chạy trên macOS có Xcode (Docker không build được app macOS: container là Linux, không có AppKit/Metal/SkyLight).
set -euo pipefail
cd "$(dirname "$0")"
DIST="$(cd .. && pwd)/dist"
DD="${TMPDIR:-/tmp}/windify-package-dd"

xcodegen generate >/dev/null
rm -rf "$DD"
# ADHOC=1: ký ad-hoc (không cần Apple Developer team) để bản tải về chạy được trên máy khác và trên GitHub Actions.
SIGN=()
[ "${ADHOC:-}" = "1" ] && SIGN=(CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=)
xcodebuild -project Windify.xcodeproj -scheme Windify -configuration Release -destination 'platform=macOS' \
  -derivedDataPath "$DD" ${SIGN[@]+"${SIGN[@]}"} build 2>&1 | grep -E "error:|\*\* BUILD" || true
APP="$DD/Build/Products/Release/Windify.app"
[ -d "$APP" ] || { echo "Build thất bại"; exit 1; }

rm -rf "$DIST"; mkdir -p "$DIST"
ditto "$APP" "$DIST/Windify.app"
codesign --verify --deep --strict "$DIST/Windify.app"
(cd "$DIST" && ditto -c -k --keepParent Windify.app Windify.zip)
echo "Xong:"; du -sh "$DIST/Windify.app" "$DIST/Windify.zip"
file "$DIST/Windify.app/Contents/MacOS/Windify" | sed 's/.*: //'
echo "Chạy: open \"$DIST/Windify.app\"   (hoặc kéo vào /Applications)"
