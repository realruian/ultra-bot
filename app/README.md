# Mac 菜单栏 App

SwiftUI 写的 Mac App（代码里的内部名是 XiaoYuan / Jarvis）。它做这几件事：

- 检查本地服务是否可用，提供恢复指引。自行启动的服务需要自行维护
- 设置：选 AI、改名字和说话风格、bot 名单、音色
- 总览、通话记录、事件和日志
- 首次设置引导可检查服务和网络、连接设备并试拨。启用接入确认后，可以允许设备连接或解除授权
- Grok 方案的通话桥：点开 Grok 客户端的语音通话，用 BlackHole 把设备的声音送进去、把 Grok 的声音截出来

## 编译

Jarvis 1.2.1 需要 macOS 26 或更高版本。使用 Xcode 命令行工具（SwiftPM）编译。公开版不附带服务器、模型或云端服务密钥，请先按[服务器说明](../server/README.md)配置并启动服务。

```bash
swift build -c release # 仅编译，不安装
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
| `scripts/test-recovery.swift`、`scripts/test-setup.swift` | 服务恢复、安装位置、防火墙和试拨状态的离线检查 |
| `scripts/test-bridge.py` | 不接硬件测一通 Grok 电话 |
