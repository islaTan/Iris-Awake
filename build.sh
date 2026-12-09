#!/bin/bash
# 构建 build/Awake.app（Apple 芯片 + Intel 通用二进制，ad-hoc 签名）。
# 只需要 Xcode Command Line Tools：xcode-select --install
set -euo pipefail

cd "$(dirname "$0")"
APP=build/Awake.app
MIN_OS=13.0

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj

for arch in arm64 x86_64; do
    swiftc -O -parse-as-library -module-name Awake \
        -target "$arch-apple-macos$MIN_OS" \
        -o "build/obj/Awake-$arch" \
        Sources/Awake/*.swift
done

lipo -create build/obj/Awake-arm64 build/obj/Awake-x86_64 -output "$APP/Contents/MacOS/Awake"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - "$APP"

echo "Built $APP"
