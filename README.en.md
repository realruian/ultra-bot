# Ultra Bot

[简体中文](README.md) · [English](README.en.md)

Build a desktop voice companion with a round display and animated expressions. Your Mac connects it to a voice service and can play music, set reminders or open apps on request.

[Project site and parts](https://realruian.github.io/ultra-bot/) · [Enclosures](shell/README.md) · [Firmware and wiring](firmware/README.md) · [Server](server/README.md) · [Mac app](app/README.md)

## Choose a model

| | Ultra Bot | Ultra Bot Max |
|---|---|---|
| Front view | <img src="img/render/views/ultra_front.webp" width="155" alt="Ultra Bot front view"> | <img src="img/render/max/front.webp" width="195" alt="Ultra Bot Max front view"> |
| Diameter | 78 mm | 160 mm |
| Board | M5Stack StopWatch (ESP32-S3) | Waveshare ESP32-P4-WIFI6-Touch-LCD-4C |
| Display | 1.75″ 466 × 466 AMOLED | 4″ 720 × 720 LCD |
| Start a call | Tap the screen or press the left button. Voice wake is disabled in this firmware | Tap the screen, press the left button or say “Alexa” |
| Accessibility | The current patch omits spoken guidance | Gestures and spoken prompts. Hold the left button for 3 seconds while idle to toggle |
| Audio input | Onboard microphone | Two onboard microphones or an optional XVF3800 USB four-mic array |
| Estimated parts cost | About CNY 360 | About CNY 480, or CNY 1,100 with the array |

Both models use off-the-shelf boards and require no custom PCB or soldering. Features reflect the firmware patches in this repository. Images are not to scale.

## Choose a voice service

- **Seed + Codex** handles real-time conversation. The Mac handles volume, music and reminders directly. A signed-in Codex CLI can handle more complex tasks.
- **Grok Bot** uses Jarvis to connect to the Grok client on your Mac. Sign in to the client and configure BlackHole 2ch. You can switch services on the device. Expressions follow the call state.

## Make your first call

Jarvis 1.2.1 requires **macOS 26 or later**. This repository contains source code. Bring your own service account, models and credentials. The linked build guides are in Chinese.

1. Print the right [enclosure](shell/README.md). For the Max buttons, speaker and microphone array, see the [wiring diagram](img/wiring-max.svg).
2. Follow the [firmware guide](firmware/README.md) to apply the patch for your board, build it and flash it.
3. Follow the [server guide](server/README.md) to prepare Python 3.10, models and configuration. Use a trusted LAN. The default command allows devices to connect without approval. For approval, run `JARVIS_REQUIRE_APPROVAL=1 python app.py` in the server directory each time you start it.
4. Build and open Jarvis with the [Mac app guide](app/README.md). Leave the server running and connect the device and Mac to the same network. If approval is enabled, verify the device ID before allowing the connection.
5. Tap the screen, say something, wait for a reply and tap again to hang up. If there is no reply, check the service status in Jarvis, then the network and voice service configuration.

## Credits and licensing

- Firmware based on [78/xiaozhi-esp32](https://github.com/78/xiaozhi-esp32) (MIT).
- Server based on [xinnan-tech/xiaozhi-esp32-server](https://github.com/xinnan-tech/xiaozhi-esp32-server) (MIT).
- Grok Bot expressions exported using [RongleCat/grok-bot-avatar-engine](https://github.com/RongleCat/grok-bot-avatar-engine) (MIT), which extracts the avatar engine from the Grok Bot client. The original creators retain rights to the designs.
- Fallback expressions ported from [jeremy-prt/bloub](https://github.com/jeremy-prt/bloub) (MIT).
- Fonts include Sora, Space Grotesk and Space Mono (SIL OFL), plus Material Symbols (Apache 2.0).

This repository is released under the [MIT License](LICENSE). Product photos belong to their respective manufacturers.
