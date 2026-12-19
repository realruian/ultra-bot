# Ultra Bot

[简体中文](README.md) · [English](README.en.md)

自己做一台能和你对话的桌面机器人。圆屏显示表情，Mac 负责连接语音服务，也可以按你的指令播放音乐、设置提醒或打开应用。

[项目主页与零件清单](https://realruian.github.io/ultra-bot/) · [外壳](shell/README.md) · [固件与接线](firmware/README.md) · [服务器](server/README.md) · [Mac App](app/README.md)

## 选哪一款

| | Ultra Bot | Ultra Bot Max |
|---|---|---|
| 外观 | <img src="img/render/views/ultra_front.webp" width="155" alt="Ultra Bot 正面"> | <img src="img/render/max/front.webp" width="195" alt="Ultra Bot Max 正面"> |
| 球体直径 | 78 mm | 160 mm |
| 开发板 | M5Stack StopWatch（ESP32-S3） | 微雪 ESP32-P4-WIFI6-Touch-LCD-4C |
| 屏幕 | 1.75 英寸，466 × 466 AMOLED | 4 英寸，720 × 720 LCD |
| 开始通话 | 轻点屏幕或短按左键。当前固件关闭了语音唤醒 | 轻点屏幕、短按左键或说「Alexa」 |
| 无障碍操作 | 当前补丁未包含语音引导 | 支持手势与语音播报。待机时长按左键 3 秒切换 |
| 拾音 | 板载麦克风 | 板载双麦，可选 XVF3800 USB 四麦阵列 |
| 参考成本 | 约 ¥360 | 约 ¥480，含四麦阵列约 ¥1100 |

两款都用现成开发板，无需自制电路板或焊接。上表以本仓库的固件补丁为准，图片未按相同比例展示。

## 选择语音服务

- **Seed + Codex**　Seed 负责实时对话。Mac 可直接处理音量、音乐和提醒等操作。更复杂的任务可交给已登录的 Codex CLI。
- **Grok Bot**　Jarvis 在 Mac 上连接 Grok 客户端。需要登录客户端并设置 BlackHole 2ch。两种方案都支持在设备上切换，屏幕表情随通话状态变化。

## 从零到第一次通话

需要一台能运行 **macOS 26 或更高版本**的 Mac 才能使用 Jarvis 1.2.1。仓库提供源码，请自行配置语音服务账号、模型和密钥。

1. 按[外壳指南](shell/README.md)打印对应尺寸的外壳。Max 的按键、扬声器和四麦阵列见[接线图](img/wiring-max.svg)。
2. 在[固件指南](firmware/README.md)中选择对应型号的补丁，按说明构建和刷写。
3. 按[服务端说明](server/README.md)准备 Python 3.10 环境、模型与配置文件。只在可信局域网运行，默认启动不要求设备确认。建议在服务目录用 `JARVIS_REQUIRE_APPROVAL=1 python app.py` 启动，每次启动都要设置该变量。
4. 按[Mac App 指南](app/README.md)编译并打开 Jarvis。保持服务运行，让设备和 Mac 连到同一网络。启用接入确认后，核对设备编号再允许连接。
5. 轻点屏幕说一句话，等设备回应，再轻点挂断。没有回应时先在 Jarvis 查看服务状态，再检查配网和语音服务配置。

## 致谢与许可

- 固件基于 [78/xiaozhi-esp32](https://github.com/78/xiaozhi-esp32)（MIT）
- 服务器基于 [xinnan-tech/xiaozhi-esp32-server](https://github.com/xinnan-tech/xiaozhi-esp32-server)（MIT）
- Grok Bot 表情数据由 [RongleCat/grok-bot-avatar-engine](https://github.com/RongleCat/grok-bot-avatar-engine)（MIT，提取自 Grok Bot 客户端）导出，造型归原作者
- 备用表情移植自 [jeremy-prt/bloub](https://github.com/jeremy-prt/bloub)（MIT）
- 字体：Sora、Space Grotesk、Space Mono（SIL OFL），Material Symbols（Apache 2.0）

本仓库以 [MIT](LICENSE) 发布。零件图片来自各厂商官网，版权归原厂。
