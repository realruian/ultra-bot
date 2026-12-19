#!/bin/zsh
# 编译「Jarvis」App，打包成 Jarvis.app，签名，装到 /Applications，然后打开。
#   ./build.sh            编译 + 安装 + 打开
#   ./build.sh --no-open  只编译安装
#   加 --force            通话中也安装（默认通话中只编译、不安装）
#   加 --with-server <目录>  把打好的服务器（build-server.sh 的输出）放进 App（交付 DMG 用，App 约 2.4G；平时不带）
#   加 --no-install       只打包签名到 build/Jarvis.app，不装、不开（make-dmg.sh 用）
set -e
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/XiaoYuan"

APP=build/Jarvis.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/XiaoYuan"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "Resources/打开前先看.txt" "$APP/Contents/Resources/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp -R Resources/icons "$APP/Contents/Resources/icons"   # 侧栏图标（原来网页用的那套）
cp -R Resources/fonts "$APP/Contents/Resources/fonts"   # 字标字体 Sora（SIL OFL，许可证在同目录）
[[ -f ../firmware/gbface.bin ]] && cp ../firmware/gbface.bin "$APP/Contents/Resources/gbface.bin"   # 可选：设备表情数据
# 后台服务（C2）：SMAppService.agent 要求 plist 在 Contents/Library/LaunchAgents/
mkdir -p "$APP/Contents/Library/LaunchAgents"
cp Resources/LaunchAgents/local.jarvis.server.plist "$APP/Contents/Library/LaunchAgents/"
cp Resources/jarvis-server.sh "$APP/Contents/Resources/jarvis-server.sh"
# 交付包：服务器整份放进 App，第一次打开时 ServerHost.installIfNeeded 拷到 ~/Library/Application Support/Jarvis/server
if [[ " $* " == *" --with-server "* ]]; then
  SERVER_SRC="${@[$(( ${@[(i)--with-server]} + 1 ))]}"
  [[ -x "$SERVER_SRC/run.sh" && -f "$SERVER_SRC/VERSION" ]] || { echo "❌ --with-server 后面要跟 build-server.sh 打出来的目录（有 run.sh、VERSION）"; exit 1; }
  ditto "$SERVER_SRC" "$APP/Contents/Resources/server"
  echo "已放进服务器：$(cat "$SERVER_SRC/VERSION")"
fi

# 用钥匙串里固定的自签名证书签名：系统权限按"标识 + 证书"认，重新编译也不会失效
if security find-certificate -c "${SIGN_ID:-Ultra Bot Local Signing}" >/dev/null 2>&1; then
  codesign --force --sign "${SIGN_ID:-Ultra Bot Local Signing}" "$APP"
else
  echo "⚠️ 没有 签名证书，用 ad-hoc 签名（每次编译后要重新给权限）"
  codesign --force --sign - "$APP"
fi

if [[ " $* " == *" --no-install "* ]]; then
  echo "已打包：$PWD/$APP（没安装）"
  exit 0
fi

# 通话中不安装：换 App 会把正在打的这通掐断（2026-11-30：别的会话重装，用户那通 10 秒就断了）。要硬装加 --force
BRIDGE_LOG="$HOME/Library/Logs/jarvis-bridge.log"
if [[ " $* " != *" --force "* ]] && pgrep -f "Jarvis.app/Contents/MacOS/XiaoYuan" >/dev/null 2>&1 && [[ -f "$BRIDGE_LOG" ]]; then
  if grep -E "事件|桥已启动" "$BRIDGE_LOG" | tail -n 1 | grep -q "call_started"; then
    echo "⚠️ Jarvis 正在通话，已编译、没有安装。等挂断后再跑一次，或加 --force 硬装（会掐断通话）"
    exit 1
  fi
fi

# 装到 /Applications（开机自启要求 App 位置固定；12-03 前装在 ~/Applications，访达「应用程序」里看不到，改了）；先关掉正在跑的
DEST="/Applications/Jarvis.app"
osascript -e 'tell application id "local.roundbot.gvb" to quit' >/dev/null 2>&1 || true
pkill -f "Jarvis.app/Contents/MacOS/XiaoYuan" 2>/dev/null || true
sleep 1
rm -rf "$HOME/Applications/Jarvis.app"   # 旧位置那份删掉，免得有两个 Jarvis
rm -rf "$DEST"
cp -R "$APP" "$DEST"
echo "已安装：$DEST"

if [[ " $* " != *" --no-open "* ]]; then
  open "$DEST"
fi
