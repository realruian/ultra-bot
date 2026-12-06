# Mac 菜单栏 App

SwiftUI 写的 Mac App（代码里的内部名是 XiaoYuan / Jarvis）。它做这几件事：

- 安装并守护本地服务器（开机自启，挂了自动重启）
- 设置：选 AI、改名字和说话风格、bot 名单、音色
- 总览、通话记录、事件和日志
- 首次安装引导：检查环境 → 系统权限 → 选择 AI → 连接设备 → 试拨
- Grok 方案的通话桥：点开 Grok 客户端的语音通话，用 BlackHole 把设备的声音送进去、把 Grok 的声音截出来

## 编译

只需要 Xcode 命令行工具（SwiftPM），不用完整 Xcode。

```bash
./build.sh            # 编译、打包成 build/Jarvis.app、签名、装到 /Applications 并打开
./build.sh --no-open  # 只装不开
```

签名：有自签名代码签名证书时用它（系统权限按「标识 + 证书」认，重新编译不用重新授权），证书名默认 `Ultra Bot Local Signing`，可用 `SIGN_ID` 环境变量换；没有就用 ad-hoc 签名，每次编译后要重新给权限。

## Grok 方案还要

1. `brew install --cask blackhole-2ch`，然后 `sudo killall coreaudiod`
2. 给 App 三个权限：辅助功能、录制系统音频、麦克风
3. Grok 客户端设置里麦克风选 **BlackHole 2ch**；Mac 设成不锁屏、不睡眠

Seed 方案不需要以上几步。

## 结构

| 位置 | 做什么 |
|---|---|
| `Sources/BridgeCore/` | Grok 通话桥：截声音、往 BlackHole 放声音、按按钮名字点 Grok 客户端（辅助功能）、本机桥 `127.0.0.1:47800` |
| `Sources/XiaoYuan/` | 主窗口、菜单栏、设置、引导、监控、服务器管理 |
| `Sources/GBFace/` | 在 App 里画设备表情 |
| `Resources/` | Info.plist、图标、字体（Sora、Space Mono，SIL OFL）、后台服务 plist |
| `scripts/test-bridge.py` | 不接硬件测一通 Grok 电话 |
