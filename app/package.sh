#!/bin/bash
# 生成可分享的 DMG 与 PKG 安装包
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="HKU 邮件摘要"
VERSION="2.1"
APP="build/${APP_NAME}.app"
DIST="build/dist"
OUT="build/release"
DMG="${OUT}/HKU邮件摘要-${VERSION}.dmg"
PKG="${OUT}/HKU邮件摘要-${VERSION}.pkg"

[ -d "$APP" ] || { echo "请先运行 ./build.sh"; exit 1; }

echo "▸ 准备打包目录…"
rm -rf "$DIST" "$OUT"
mkdir -p "$DIST" "$OUT"

# --- DMG：应用 + 应用程序快捷方式 + 说明 ---
cp -R "$APP" "$DIST/"
cp Resources/dist/首次打开必读.txt "$DIST/"
ln -s /Applications "$DIST/应用程序"

echo "▸ 生成 DMG…"
hdiutil create -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "$DIST" -ov -format UDZO -fs HFS+ \
  "$DMG" >/dev/null
echo "   $(du -h "$DMG" | cut -f1)  $DMG"

# --- PKG：安装到 /Applications ---
echo "▸ 生成 PKG…"
PKGROOT="build/pkgroot"
rm -rf "$PKGROOT"
mkdir -p "$PKGROOT/Applications"
cp -R "$APP" "$PKGROOT/Applications/"

pkgbuild --root "$PKGROOT" \
  --identifier "com.white.hkumail.digest" \
  --version "${VERSION}" \
  --install-location "/" \
  build/component.pkg >/dev/null

cat > build/welcome.txt <<'TXT'
HKU 邮件摘要 2.1

这是一个本地运行的邮件摘要工具：
· 接入大模型，逐封分析邮件：归类、一句话概括、提炼行动与截止时间
· 新分类法：课程学习 / 求职实习 / 行政事务 / 活动讲座 / 个人通信 / 通知推广 / 其他
· AI 每日概览与每周回顾，自动生成日报 / 周报与紧急事务清单

应用将安装到「应用程序」文件夹。
TXT

cat > build/conclusion.txt <<'TXT'
安装完成。

首次打开：请到「应用程序」里对着图标 右键 → 打开，
再点一次「打开」（因为本应用未做 Apple 公证）。

然后用你自己的 HKU 账号登录一次即可。
TXT

productbuild --distribution /dev/stdin \
  --package-path build --resources build \
  --identifier "com.white.hkumail.digest.pkg" \
  "$PKG" <<DISTEOF
<?xml version="1.0" encoding="UTF-8"?>
<installer-gui-script minSpecVersion="1">
    <title>HKU 邮件摘要</title>
    <options require-scripts="false" customize="never" rootVolumeOnly="false"/>
    <domains enable_localSystem="true" enable_currentUserHome="false"/>
    <welcome file="welcome.txt" mime-type="text/plain"/>
    <conclusion file="conclusion.txt" mime-type="text/plain"/>
    <choices-outline>
        <line choice="default"/>
    </choices-outline>
    <choice id="default" visible="false">
        <pkg-ref id="com.white.hkumail.digest"/>
    </choice>
    <pkg-ref id="com.white.hkumail.digest" version="${VERSION}" onConclusion="none">component.pkg</pkg-ref>
</installer-gui-script>
DISTEOF

echo "   $(du -h "$PKG" | cut -f1)  $PKG"
echo "▸ 完成"
