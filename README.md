# Ultra Bot

放在桌上的开源 AI 语音终端。喊一声就能和 AI 通话，让它替你操作 Mac。

**主页：<https://realruian.github.io/ultra-bot/>**（功能、工作原理、硬件清单、制作步骤）

| | Ultra Bot | Ultra Bot Max |
|---|---|---|
| 尺寸 | 球形，直径 78 mm | 球形，直径 160 mm |
| 开发板 | M5Stack StopWatch（ESP32-S3） | 微雪 ESP32-P4-WIFI6-Touch-LCD-4C |
| 屏幕 | 1.75 英寸 466×466 AMOLED | 4 英寸 720×720 LCD |
| 大致成本 | 约 ¥360 | 约 ¥480（加四麦阵列约 ¥1100） |

两台都用现成开发板，不用画电路板、不用焊接。

## 能做什么

- 本地唤醒词，或轻点屏幕开始通话；AI 说话时可以直接插话
- 两种 AI，设备设置里切换：
  - **Seed + Codex**：火山引擎端到端实时语音对话；开应用、放音乐、提醒、调亮度音量由 Mac 直接办，复杂的交给 Codex 命令行
  - **Grok Bot**：Mac App 操作 Grok 客户端发起语音通话
- 表情随聆听、思考、回答切换；无障碍模式（手势照 VoiceOver，全程语音播报）

## 仓库结构

| 目录 | 内容 |
|---|---|
| [`firmware/`](firmware/) | 设备固件（基于 xiaozhi-esp32 的改动）和编译刷写说明 |
| [`server/`](server/) | Mac 上的本地服务器（基于 xiaozhi-esp32-server 的改动）和配置示例 |
| [`app/`](app/) | Mac 菜单栏 App（SwiftUI） |
| [`shell/`](shell/) | 3D 打印外壳 |
| `index.html`、`img/` | 主页（GitHub Pages） |

## 怎么做一台

1. 照主页的硬件清单买料
2. 打印外壳（[shell/](shell/)）
3. 刷固件（[firmware/](firmware/)）
4. 在 Mac 上装服务器（[server/](server/)）和 App（[app/](app/)）
5. 设备开机扫码配网，轻点屏幕试一通

## 注意

只在可信局域网里使用。默认启动时设备无需确认即可接入。建议按[服务器说明](server/README.md)启用首次接入确认，在 Mac 上核对设备编号后再允许连接。

## 致谢与许可

- 固件基于 [78/xiaozhi-esp32](https://github.com/78/xiaozhi-esp32)（MIT）
- 服务器基于 [xinnan-tech/xiaozhi-esp32-server](https://github.com/xinnan-tech/xiaozhi-esp32-server)（MIT）
- Grok Bot 表情数据由 [RongleCat/grok-bot-avatar-engine](https://github.com/RongleCat/grok-bot-avatar-engine)（MIT，提取自 Grok Bot 客户端）导出，造型归原作者
- 备用表情移植自 [jeremy-prt/bloub](https://github.com/jeremy-prt/bloub)（MIT）
- 字体：Sora、Space Grotesk、Space Mono（SIL OFL），Material Symbols（Apache 2.0）

本仓库以 [MIT](LICENSE) 发布。零件图片来自各厂商官网，版权归原厂。
