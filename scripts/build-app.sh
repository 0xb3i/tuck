#!/usr/bin/env bash
# 构建 Release 版并打包为 build/Tuck.app（ad-hoc 签名）。
# 用法：scripts/build-app.sh [--install]   加 --install 时复制到 /Applications 并启动。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Tuck.app"

cd "$ROOT"
swift build -c release --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/Tuck"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Tuck"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
codesign --force --sign - --timestamp=none "$APP"
echo "已生成 $APP"

if [[ "${1:-}" == "--install" ]]; then
  pkill -x Tuck 2>/dev/null || true
  rm -rf /Applications/Tuck.app
  cp -R "$APP" /Applications/Tuck.app
  open /Applications/Tuck.app
  echo "已安装到 /Applications/Tuck.app 并启动"
fi
