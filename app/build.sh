#!/bin/bash
# 编译并打包 HKU 邮件摘要.app（通用二进制：Apple Silicon + Intel）
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="HKU 邮件摘要"
BUNDLE="build/${APP_NAME}.app"
BIN="$BUNDLE/Contents/MacOS/HKUMailDigest"
VERSION="2.0"

SDK=$(xcrun --show-sdk-path)
COMMON=(-O -module-cache-path .cache -parse-as-library -sdk "$SDK" -target macos13.0
        Sources/Core/*.swift Sources/Net/*.swift Sources/UI/*.swift
        -framework SwiftUI -framework AppKit -framework WebKit -framework UserNotifications)

echo "▸ 编译 arm64…"
mkdir -p .cache build
xcrun swiftc "${COMMON[@]}" -target arm64-apple-macos13.0 -o build/HKUMailDigest-arm64
echo "▸ 编译 x86_64…"
xcrun swiftc "${COMMON[@]}" -target x86_64-apple-macos13.0 -o build/HKUMailDigest-x86

echo "▸ 合并为通用二进制…"
lipo -create build/HKUMailDigest-arm64 build/HKUMailDigest-x86 -output build/HKUMailDigest
lipo -info build/HKUMailDigest

echo "▸ 组装 App Bundle…"
rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"
cp build/HKUMailDigest "$BIN"
cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"
[ -f Resources/AppIcon.icns ] && cp Resources/AppIcon.icns "$BUNDLE/Contents/Resources/AppIcon.icns"
cp Resources/DigiCertTLSRSASHA4096RootG5.cer "$BUNDLE/Contents/Resources/DigiCertTLSRSASHA4096RootG5.cer"

echo "▸ 代码签名（ad-hoc）…"
codesign --force --deep --sign - "$BUNDLE" >/dev/null 2>&1 || true

echo "▸ 完成：$BUNDLE"
