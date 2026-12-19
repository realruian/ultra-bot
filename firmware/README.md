# 固件

基于 [xiaozhi-esp32](https://github.com/78/xiaozhi-esp32)（MIT）修改，基线提交 `4de00ae`。这里放的是相对基线的改动：

| 文件 | 设备 | 板子目录 |
|---|---|---|
| `ultra-bot-max.patch` | Ultra Bot Max（微雪 ESP32-P4-WIFI6-Touch-LCD-4C） | `main/boards/superbot/` |
| `ultra-bot.patch` | Ultra Bot（M5Stack StopWatch） | `main/boards/m5stack/stopwatch/` |

> **唤醒方式 / Voice wake**
>
> Ultra Bot 的补丁将 `kWakeWordOn` 固定为 `false`。编译参数只选择模型，无法打开语音唤醒。请轻点屏幕或短按左键。Max 支持 Alexa 唤醒。
>
> The Ultra Bot patch sets `kWakeWordOn` to `false`. Selecting a model at build time leaves voice wake disabled. Tap the screen or press the left button. Max supports Alexa wake-up.

## 1. 准备

- 装 [ESP-IDF](https://docs.espressif.com/projects/esp-idf/)（我们用 v6.1）。
- 拿到源码并打上改动：

```bash
git clone https://github.com/78/xiaozhi-esp32.git
cd xiaozhi-esp32
git checkout 4de00ae
git apply /path/to/ultra-bot/firmware/ultra-bot-max.patch   # Ultra Bot 换成 ultra-bot.patch
```

## 2. 编译

```bash
. $IDF_PATH/export.sh
# Ultra Bot Max
python scripts/build.py superbot --name superbot --language zh-CN --wake-word wn9_alexa
# Ultra Bot
python scripts/build.py m5stack/stopwatch --name m5stack-stopwatch --language zh-CN --wake-word wn9_alexa
```

唤醒词只能用 `--wake-word` 指定：`build.py` 每次都会重新生成 `sdkconfig`，手改会被冲掉。可选的唤醒词见 ESP-SR 的 WakeNet 模型列表。

## 3. 刷写

第一次整片刷（USB-C 连 Mac，串口号用 `ls /dev/cu.usb*` 查）：

```bash
idf.py -p /dev/cu.usbmodemXXXX flash
```

以后只改程序时，只刷应用分区，Wi-Fi 设置不会丢：

| 设备 | 应用分区地址 |
|---|---|
| Ultra Bot Max | `0x200000`（P4 的启动程序在 `0x2000`，不是 `0x0`） |
| Ultra Bot | `0x20000` |

```bash
python -m esptool --chip esp32p4 -p /dev/cu.usbmodemXXXX write-flash 0x200000 build/xiaozhi.bin
```

## 4. 可选：大号中文字体（只有 Max）

Max 的界面按 720×720 原生画，正文用 47px 中文字体，烧在 `0x1400000`。没烧会自动退回小智自带的 30px，只是字小一圈。

字体用小智的 [xiaozhi-fonts](https://github.com/78/xiaozhi-fonts) 生成：`scripts/build.py common --size 47 --bpp 4`，只用 Noto Sans 和 Noto Sans SC。然后：

```bash
python -m esptool --chip esp32p4 -p /dev/cu.usbmodemXXXX write-flash 0x1400000 font_noto_sans_common_47_4.bin
```

## 5. 表情

固件里有两套表情，开机自动选：

| 表情 | 来源 | 怎么用 |
|---|---|---|
| Grok Bot 表情（默认） | 数据 `gbface.bin` 由 [RongleCat/grok-bot-avatar-engine](https://github.com/RongleCat/grok-bot-avatar-engine)（MIT）导出，那个项目是从 Grok Bot 客户端提取的头像引擎；表情造型归原作者 | 把 `gbface.bin` 烧到表情分区（见下） |
| bloub（备用） | 移植自 [jeremy-prt/bloub](https://github.com/jeremy-prt/bloub)（MIT），编译进固件 | 没烧 `gbface.bin` 时自动用它 |

```bash
# Ultra Bot Max
python -m esptool --chip esp32p4 -p /dev/cu.usbmodemXXXX write-flash 0x1000000 gbface.bin
# Ultra Bot
python -m esptool --chip esp32s3 -p /dev/cu.usbmodemXXXX write-flash 0x410000 gbface.bin
```

Mac App 编译时如果 `firmware/gbface.bin` 在，也会带上它，在 App 里画同样的表情。

自己重新导出：克隆 grok-bot-avatar-engine，然后 `node gbface-export/export.mjs <克隆目录> gbface.bin`。脚本开头补了上游缺的 5 个函数，30 个状态都能导出。

## 找 Mac

设备开机在局域网广播找服务器，找不到再试 mDNS 和上次记下的地址，一般不用配置。网络里广播不通时，把补丁里 `CONFIG_OTA_URL` 的 `your-mac.local` 换成你 Mac 的名字（系统设置 › 通用 › 共享 › 本地主机名）再编译。

## Max 接线

![Ultra Bot Max 接线图](../img/wiring-max.svg)

| 按键模块 | 开发板 40 针排座 |
|---|---|
| 左键 S | GPIO20 |
| 右键 S | GPIO21 |
| V | 3V3（**别接 5V**，模块自带上拉，会把 5V 灌进芯片引脚） |
| G | GND |

排座是母座，按键模块自带的线也是母头，中间用公对母杜邦线转接。

用 reSpeaker XVF3800 USB 四麦阵列时：插开发板的 USB-A 口，扬声器改插阵列的喇叭口；开机时插着就自动用它收音和放音，中途拔插要重启。
