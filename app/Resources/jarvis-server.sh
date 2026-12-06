#!/bin/zsh
# Jarvis 后台服务的入口（launchd 跑它，见 LaunchAgents/local.jarvis.server.plist）。
# 服务器装在 ~/Library/Application Support/Jarvis/server（安装包放的），日志写 ~/Library/Logs/Jarvis/xiaozhi-server.log
[[ -n "$HOME" ]] || HOME="$(dscl . -read /Users/$(id -un) NFSHomeDirectory | awk '{print $2}')"
export HOME
SERVER="$HOME/Library/Application Support/Jarvis/server"
LOGS="$HOME/Library/Logs/Jarvis"
mkdir -p "$LOGS"
if [[ ! -x "$SERVER/run.sh" ]]; then
  echo "$(date '+%F %T') 没装 Jarvis 服务器（$SERVER），不启动" >> "$LOGS/xiaozhi-server.log"
  exit 0
fi
# 只给测试用：有 test.env 就读（改端口、关广播等），交付的包里没有这个文件
[[ -f "$SERVER/test.env" ]] && source "$SERVER/test.env"
exec "$SERVER/run.sh" >> "$LOGS/xiaozhi-server.log" 2>&1
