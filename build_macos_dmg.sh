#!/usr/bin/env bash
# ============================================================================
#  NCM Converter - macOS 一键打包 DMG 安装镜像脚本
#
#  用法（在 Mac 终端中，于仓库根目录执行）：
#      bash build_macos_dmg.sh
#
#  产出：
#      dist/NCMConverter-3.0.0-macOS.dmg
#
#  DMG 内含：
#      - NCMConverter.app（拖入旁边的 Applications 快捷方式即完成安装）
#      - Applications 文件夹快捷方式
#      - 首次打开说明.txt（未签名应用的 macOS 放行说明）
# ============================================================================
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

VERSION="3.0.0"
APP_NAME="NCMConverter"

if ! command -v flutter >/dev/null 2>&1; then
  echo "[错误] 未找到 flutter 命令，请先安装 Flutter stable 并加入 PATH："
  echo "       https://docs.flutter.dev/get-started/install/macos"
  exit 1
fi

echo "[1/4] flutter pub get ..."
flutter pub get

echo "[2/4] 运行静态检查与测试 ..."
flutter analyze
flutter test

echo "[3/4] 构建 macOS Release (NCMConverter.app) ..."
flutter build macos --release

BUILD_OUT="build/macos/Build/Products/Release"
APP_SRC="$BUILD_OUT/$APP_NAME.app"
if [ ! -d "$APP_SRC" ]; then
  # 兼容个别旧版 Flutter 按 project_name 输出 ncm_converter.app 的情况
  if [ -d "$BUILD_OUT/ncm_converter.app" ]; then
    APP_SRC="$BUILD_OUT/ncm_converter.app"
  else
    echo "[错误] 未在 $BUILD_OUT 下找到构建出的 .app 文件" >&2
    exit 1
  fi
fi

# 若设置了签名证书，则做 ad-hoc / 开发者签名（可选，默认 ad-hoc 提升兼容性）
SIGN_ID="${CODESIGN_IDENTITY:--}"
echo "对应用进行签名: identity=$SIGN_ID"
codesign --force --deep --sign "$SIGN_ID" "$APP_SRC" 2>/dev/null || true

echo "[4/4] 打包 DMG ..."
mkdir -p dist
STAGING="$(mktemp -d "${TMPDIR:-/tmp}/ncm_dmg_XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT

cp -R "$APP_SRC" "$STAGING/$APP_NAME.app"
ln -s /Applications "$STAGING/Applications"

cat > "$STAGING/首次打开说明.txt" <<'TXT'
NCM 转换器 macOS 版安装与首次打开说明
=====================================

1. 安装
   将左侧的「NCMConverter.app」拖进右侧的「Applications」文件夹。

2. 首次打开（因未购买 Apple 开发者签名公证）
   - 方法 A：在 Finder 的「应用程序」里右键 NCMConverter，选择「打开」，再点「打开」。
   - 方法 B：若提示「已损坏，无法打开」，打开终端执行：
       xattr -cr /Applications/NCMConverter.app
     之后即可正常双击运行。

3. 可选：FLAC 转 MP3 功能需要 ffmpeg
   安装 Homebrew 后执行：brew install ffmpeg
   程序会自动在 /opt/homebrew/bin/ffmpeg、/usr/local/bin/ffmpeg 及 PATH 中查找。

4. 命令行用法（可选）
   /Applications/NCMConverter.app/Contents/MacOS/NCMConverter <文件或文件夹> -r
TXT

OUT_DMG="$ROOT/dist/NCMConverter-${VERSION}-macOS.dmg"
hdiutil create -volname "NCM Converter" -srcfolder "$STAGING" -ov -format UDZO "$OUT_DMG"

echo ""
echo "[完成] macOS 安装镜像已生成："
echo "       $OUT_DMG"
