# 本地服务器

跑在 Mac 上，设备通过局域网连它。基于 [xiaozhi-esp32-server](https://github.com/xinnan-tech/xiaozhi-esp32-server)（MIT）修改，基线提交 `242a701`。

改动（`xiaozhi-server.patch`）主要有：

| 文件 | 做什么 |
|---|---|
| `core/handle/seedRealtime.py` | Seed 端到端实时语音：设备音频直接进、直接出 |
| `core/handle/assistantTools.py` | Seed 交给 Codex 办的事、提醒、日程 |
| `core/handle/macControl.py` + `tools/mac-helper/` | 操作 Mac：应用、音乐、音量、亮度、Wi-Fi、关机（先问再做） |
| `core/handle/grokCall.py` | Grok 方案：和 Mac App 里的通话桥对接 |
| `core/utils/wakeVerify.py` | 唤醒二次确认：SenseVoice 再听一遍，不像唤醒词就挂断 |
| `core/discovery.py` | 回应设备的局域网广播，让设备找到这台 Mac |
| `core/api/panel_handler.py` 等 | 给 Mac App 用的接口：设置、通话记录、bot 名单 |

## 1. 装

需要 Python 3.10，以及 Homebrew 的 `opus` 和 `ffmpeg`。

```bash
brew install opus ffmpeg
git clone https://github.com/xinnan-tech/xiaozhi-esp32-server.git
cd xiaozhi-esp32-server
git checkout 242a701
git apply /path/to/ultra-bot/server/xiaozhi-server.patch
cd main/xiaozhi-server
python3.10 -m venv .venv && . .venv/bin/activate
pip install -r requirements.txt
```

SenseVoice 模型（唤醒二次确认用）按上游文档下载到 `models/SenseVoiceSmall/`。

## 2. 配置

```bash
mkdir -p data
cp /path/to/ultra-bot/server/config.example.yaml data/.config.yaml
echo "你的 Seed 实时语音 Key" > data/.seedrealtime_key
```

然后在 `data/.config.yaml` 里填火山引擎的 AppID、Access Token 和方舟 API Key。`realtime.provider` 选模型：`seed` 是 Seed + Codex，`grokcall` 是 Grok Bot。

| 方案 | 还要准备 |
|---|---|
| Seed + Codex | 装好 [Codex 命令行](https://github.com/openai/codex) 并登录 |
| Grok Bot | 装好 Grok Mac 客户端并登录；装 BlackHole 2ch；运行 Mac App（里面有通话桥） |

## 3. 运行

```bash
python app.py
```

也可以启用首次接入确认。关闭已在运行的服务，打开新版 Mac App，用以下命令启动服务。

```bash
JARVIS_REQUIRE_APPROVAL=1 python app.py
```

核对设备编号后，在 Jarvis 中点击「允许连接」，等待设备重新连接。可以在 App 中解除授权。每次启动服务都要设置这个环境变量。授权记录保存在服务数据目录的 `device_access.json`，其中包含设备凭据，请勿分享或提交。

设备开机后会自己找到这台 Mac。第一次操作 Mac 时，系统会要求给「辅助功能」等权限；`tools/mac-helper` 会在第一次用时自动用 `swiftc` 编译。

## 注意

- 默认启动方式不要求设备确认。启用确认后，部分接口仍依赖设备编号和局域网地址。请始终使用可信网络，不要将端口暴露到公网。管理面板只接受本机访问。
- 调试录音默认关闭。需要排查通话时，可在 App 里打开，用完后请关闭。
- Seed 声纹为可选功能，需要在 Python 环境中安装 `sherpa-onnx`，并自行准备兼容的 CAM++ 模型，默认路径为 `~/Library/Application Support/xiaozhi/voiceprint/campplus_zh.onnx`。模型可用后，App 才会显示声纹设置。
- 关机、重启、睡眠这类操作，服务器会核对是否先问过、你是否在问过之后亲口说了「确定」，AI 自己说的不算。
- 定时提醒存在内存里，服务器重启会丢。
