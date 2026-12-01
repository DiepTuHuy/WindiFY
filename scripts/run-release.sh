#!/bin/bash
# Build bản Release (đã tối ưu, không gắn debugger) rồi chạy ngoài Xcode, để đánh giá độ mượt thật.
set -e
cd "$(dirname "$0")/.."
xcodegen generate >/dev/null
xcodebuild -project Windify.xcodeproj -scheme Windify -configuration Release -destination 'platform=macOS' -derivedDataPath build build | grep -E "error:|BUILD" || true
pkill -x Windify 2>/dev/null || true
open build/Build/Products/Release/Windify.app
echo "Đã chạy bản Release. Thoát bằng icon trên menu bar -> Thoát Windify."
