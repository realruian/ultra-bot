import AppKit
import AVFoundation
import BridgeCore
import SwiftUI

/// 系统录音权限（截 Grok Bot 的声音要它）：没有公开接口能查，用系统 TCC 的预检（读不到就当没问过，最后的试通话会验）
enum AudioCapturePerm {
    private typealias Preflight = @convention(c) (CFString, CFDictionary?) -> Int
    private static let fn: Preflight? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/TCC.framework/TCC", RTLD_NOW),
              let s = dlsym(h, "TCCAccessPreflight") else { return nil }
        return unsafeBitCast(s, to: Preflight.self)
    }()
    /// 0 允许 / 1 拒绝 / 2 没问过
    /// 系统无法提供状态时显示未知，交由用户核对。
    static var status: Int { fn?("kTCCServiceAudioCapture" as CFString, nil) ?? -1 }

    /// 没问过：建一下全局截声再拆掉，系统就会弹窗问；拒绝过：只能去系统设置里开
    static func request() {
        if status == 1 || status < 0 {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!)
            return
        }
        DispatchQueue.global().async { _ = try? AppTap(bundlePrefix: "*", mute: false) { _ in } }
    }
}

/// 清单步骤里的一行
struct ObItem {
    let title: String
    let why: String
    let ok: Bool
    var fix: (String, () -> Void)? = nil
    var icon = "circle"     // 行首图标（SF Symbol，12-06 引导重做）
    var waiting = false     // 不是出错、是在等它自己好（正在安装）：显示转圈，不显示感叹号
    var op: String? = nil   // 修复按钮走的 Ops 动作：失败原因写在这一行下面（12-03：原来只在主窗口底部提示条里显示，引导页看不到）
}

@MainActor
enum Onboarding {
    static let key = "onboarded"
    static var done: Bool { UserDefaults.standard.bool(forKey: key) }
    private static let bookmark = "setup.v2.step"
    static var paused: Bool { UserDefaults.standard.object(forKey: bookmark) != nil }
    nonisolated static let wakeWordOn = false
    nonisolated static let wakeWord = "Alexa"
    private static var store: PanelStore { .shared }
    private static var model: AppModel { .shared }
    static var step: Step { Step(rawValue: store.obStep) ?? .welcome }
    enum Step: Int, CaseIterable {
        case welcome, mac, perms, bot, watch, call, done, wifi, pair, extras
        var name: String {
            switch self {
            case .welcome: "欢迎"
            case .mac: "检查 Mac"
            case .watch, .wifi: "设备联网"
            case .pair: "确认连接"
            case .call: "试通话"
            case .extras: "更多功能"
            case .perms: "Grok Bot 环境"
            case .bot: "选择主 bot"
            case .done: "完成"
            }
        }
        var parent: Self { self == .wifi ? .watch : self }
        var isGrok: Bool { self == .perms || self == .bot }
    }
    static var titled: [Step] { step.isGrok ? [.perms, .bot] : [.mac, .watch, .pair, .call, .extras] }
    static var diagnostic: String {
        guard store.onboarding else { return paused ? "已暂停" : done ? "已完成" : "尚未开始" }
        return step.name
    }
    static var online: Bool { store.obPreview ? store.serverOk == true : model.serverReachable && store.serverOk == true }
    static var macReady: Bool { online && store.obLAN && store.obFirewall != .blocked }
    static var candidates: [Dev] {
        guard online else { return [] }
        return store.devices.filter { d in
            d.reachable && (store.snap.trusted.isEmpty || store.snap.trusted.contains { $0.device == d.id.uppercased() })
        }
    }
    static var watch: Dev? {
        guard let id = store.obTarget else { return nil }
        return candidates.first { $0.id.lowercased() == id.lowercased() }
    }
    static var grok: Bool { model.grokMode }
    static var trialOK: Bool {
        if grok { return store.obGrokActive && store.obSawCall && store.obMicOk == true && store.obCallError == nil }
        return store.obTrial == .replied
    }
    static var macItems: [ObItem] {
        let server: ObItem
        if online {
            server = ObItem(title: "后台服务已连接", why: "保持 Jarvis 打开。Mac 睡眠或合盖后会断开连接。", ok: true, icon: "server.rack")
        } else if model.serverReachable {
            server = ObItem(title: "正在同步设备列表", why: "长时间没有响应时，可重新连接。", ok: false,
                            fix: ("重新连接", { store.reload() }), icon: "arrow.triangle.2.circlepath")
        } else {
            let state = model.recovery
            let action: (String, () -> Void)? = state.action.map { label in (label, { model.perform(.restartServer) }) }
            server = ObItem(title: state.title, why: model.recoveryDetail, ok: false, fix: action,
                            icon: "server.rack", waiting: state.isWaiting, op: "server")
        }
        var list = [
            server,
            ObItem(title: store.obLAN ? "Mac 已接入局域网" : "Mac 还没有局域网地址",
                   why: store.obLAN ? "请使用能上网的私人网络，避免访客 Wi-Fi。" : "连接 Wi-Fi 或插入网线，等待 Mac 获得地址。",
                   ok: store.obLAN, fix: ("网络设置", { openNetwork() }), icon: "network")
        ]
        if store.obFirewall == .blocked { list.append(firewallItem) }
        if model.loginItemStatus == .requiresApproval {
            list.append(ObItem(title: "登录时自动打开（可选）", why: "允许后，重启 Mac 时无需手动打开 Jarvis。", ok: false,
                               fix: ("登录项", { model.openLoginItemsSettings() }), icon: "power"))
        }
        return list
    }
    static func openNetwork(firewall: Bool = false) {
        let path = "x-apple.systempreferences:com.apple.Network-Settings.extension" + (firewall ? "?Firewall" : "")
        if let url = URL(string: path) { NSWorkspace.shared.open(url) }
    }
    static var firewallItem: ObItem {
        ObItem(title: store.obFirewall == .blocked ? "防火墙阻止了连接" : "检查防火墙",
               why: "在“网络 → 防火墙 → 选项”中，允许 Jarvis 的 python3.10 接收传入连接。",
               ok: false, fix: ("防火墙", { openNetwork(firewall: true) }), icon: "shield")
    }
    static var grokItems: [ObItem] {
        let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: grokBundleID) != nil
        let running = !NSRunningApplication.runningApplications(withBundleIdentifier: grokBundleID).isEmpty
        let cap = store.obAudioCapture
        return [
            ObItem(title: "Grok Bot", why: installed ? "请登录并保持窗口打开。" : "请先安装 Grok Bot 客户端并登录。",
                   ok: running, fix: installed ? ("打开", { model.perform(.openGrokBot) }) : nil, icon: "app.badge", op: "grok"),
            ObItem(title: "BlackHole 2ch", why: "安装后在 Grok Bot 中选择它作为麦克风。记下原来的输入设备。",
                   ok: Audio.devices().contains { $0.name.localizedCaseInsensitiveContains(blackHoleName) && $0.ins == 2 && $0.outs == 2 }, fix: ("下载", {
                       NSWorkspace.shared.open(URL(string: "https://existential.audio/blackhole/")!)
                   }), icon: "waveform"),
            ObItem(title: "辅助功能", why: "允许 Jarvis 在 Grok Bot 中接听和挂断。", ok: AX.isTrusted,
                   fix: ("前往设置", { model.perform(.accessibility) }), icon: "accessibility"),
            ObItem(title: "麦克风", why: "将设备的声音送入虚拟麦克风。", ok: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                   fix: ("前往授权", { model.perform(.microphone) }), icon: "mic"),
            ObItem(title: "系统录音", why: cap < 0 ? "无法读取状态，请在系统设置中核对后试通话。" : "将 Grok Bot 的声音传回设备。",
                   ok: cap == 0, fix: (cap == 2 ? "允许" : "前往设置", { AudioCapturePerm.request() }), icon: "speaker.wave.2")
        ]
    }
    static var grokReady: Bool {
        !store.obGrokItems.isEmpty && store.obGrokItems.allSatisfy { $0.ok || ($0.icon == "speaker.wave.2" && store.obAudioCapture < 0) }
    }
    // MARK: Codex（12-06，可选）：服务器写死的常用指令以外，交给本机 Codex 办（assistantTools._find_codex_bin，路径同那边）。
    // 没装 / 没登录不卡引导。要看界面、点鼠标的事要 Codex App（自带「电脑操作」），只装 CLI 只能跑命令

    static var codexBin: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/Applications/Codex.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
            "/opt/homebrew/bin/codex", "/usr/local/bin/codex", home + "/.local/bin/codex",
        ].first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    static var codexApp: URL? {
        ["/Applications/Codex.app", "/Applications/ChatGPT.app"].map { URL(fileURLWithPath: $0) }
            .first { FileManager.default.fileExists(atPath: $0.appending(path: "Contents/Resources/codex-cli").path) }
    }
    /// 只判断是否存在登录记录，凭证是否过期需由 Codex 本身确认。
    static var codexLoggedIn: Bool {
        FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/auth.json").path)
    }

    static var codexItem: ObItem {
        let title = "Codex"
        guard codexBin != nil else {
            return ObItem(title: title, why: "用于完成常用指令以外的电脑操作。安装 Codex App 并登录 ChatGPT 账户。", ok: false,
                          fix: ("下载 Codex", { NSWorkspace.shared.open(URL(string: "https://openai.com/codex/")!) }),
                          icon: "terminal")
        }
        guard codexLoggedIn else {
            if let app = codexApp {
                return ObItem(title: title, why: "未找到登录记录。打开 Codex 并登录 ChatGPT 账户。", ok: false,
                              fix: ("打开 Codex", { NSWorkspace.shared.open(app) }), icon: "terminal")
            }
            return ObItem(title: title, why: "未找到登录记录。请在“终端”中运行 codex login。", ok: false,
                          fix: ("拷贝命令", {
                              NSPasteboard.general.clearContents()
                              NSPasteboard.general.setString("codex login", forType: .string)
                          }), icon: "terminal")
        }
        return ObItem(title: title, why: codexApp == nil ? "已找到命令行和登录记录。操作界面需安装 Codex App。" : "已找到 App 和登录记录。请试用一次以确认登录有效。", ok: true,
                      icon: "terminal")
    }

    /// 防火墙开着、又没放行服务器用的 python → 手表连不进来（12-03 审查）。在后台线程跑 socketfilterfw，结果放 store
    static func checkFirewall() {
        Task.detached {
            let py = firewallProgram()

            func run(_ args: [String]) -> String {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/libexec/ApplicationFirewall/socketfilterfw")
                p.arguments = args
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = FileHandle.nullDevice
                guard (try? p.run()) != nil else { return "" }
                let out = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                return String(decoding: out, as: UTF8.self)
            }
            let state = SetupCheck.firewall(state: run(["--getglobalstate"]), rule: run(["--getappblocked", py]))
            await MainActor.run { PanelStore.shared.obFirewall = state }
        }
    }

    nonisolated private static func firewallProgram() -> String {
        if ServerHost.legacyLoaded {
            let venv = FileManager.default.homeDirectoryForCurrentUser
                .appending(path: "Library/Application Support/xiaozhi/server/main/xiaozhi-server/.venv/bin/python").path
            return (try? FileManager.default.destinationOfSymbolicLink(atPath: venv)).map {
                URL(fileURLWithPath: $0, relativeTo: URL(fileURLWithPath: venv).deletingLastPathComponent()).resolvingSymlinksInPath().path
            } ?? venv
        }
        return ServerHost.bundledServer.appending(path: "python/bin/python3.10").path
    }

    static func decide() {
        guard !store.onboardDecided else { return }
        store.onboardDecided = true
        if !done { start() }
    }

    static func start(at requested: Step? = nil) {
        store.start()
        store.onboardDecided = true
        store.pickerShown = false
        store.onboarding = true
        store.obTarget = nil
        store.obFromExtras = false
        store.obSwitching = false
        let saved = Step(rawValue: UserDefaults.standard.integer(forKey: bookmark)) ?? .welcome
        // 重新进入时不能沿用上一台设备的通话结果。完成页之前已经由用户听过并确认。
        let restore: Step = saved == .call ? .pair : (saved == .bot ? .perms : saved)
        go(requested ?? restore)
        checkFirewall()
    }

    static func prepareGrok() {
        if store.onboarding && step == .extras {
            store.obFromExtras = true
            go(.perms)
        } else { start(at: .perms) }
    }

    static func pause() {
        store.onboarding = false
        store.obSwitching = false
        store.obGrokItems = []
    }
    static func finish() {
        guard step == .done else { return }
        UserDefaults.standard.removeObject(forKey: bookmark)
        UserDefaults.standard.removeObject(forKey: "onboardStep")
        UserDefaults.standard.set(true, forKey: key)
        pause()
    }

    static func back() {
        switch step {
        case .welcome, .done: break
        case .mac: go(.welcome)
        case .watch: go(.mac)
        case .wifi, .pair: go(.watch)
        case .call: go(.pair)
        case .extras: go(.pair)
        case .perms:
            if store.obFromExtras { go(.extras) } else { pause() }
        case .bot: go(.perms)
        }
    }

    static func go(_ step: Step) {
        store.obStepAt = Date()
        store.obHelp = false
        store.obStep = step.rawValue
        store.obLAN = !AppModel.macSubnets().isEmpty
        if step == .watch { store.obTarget = nil }
        if step == .call {
            store.obTrial = .ready
            store.obSawCall = false
            store.obGrokActive = false
            store.obMicOk = nil
            store.obCallError = nil
        }
        if step == .mac || step == .pair { checkFirewall() }
        if step.isGrok { refreshGrok() } else { store.obGrokItems = [] }
        if step == .bot { Task { await store.loadBots() } }
        if step == .extras { Monitor.shared.checkNotifyPermission() }
        if !step.isGrok || !store.obFromExtras {
            UserDefaults.standard.set(step.rawValue, forKey: bookmark)
        }
    }

    static func refreshGrok() {
        store.obAudioCapture = AudioCapturePerm.status
        store.obGrokItems = grokItems
    }

    static func tick() {
        guard store.onboarding, !store.obPreview else { return }
        store.obLAN = !AppModel.macSubnets().isEmpty
        if step.isGrok {
            refreshGrok()
            if step == .bot, online, !store.botRosterOk || store.botAll.isEmpty {
                Task { await store.loadBots() }
            }
        }
        if store.obSwitching && !Ops.shared.busy("provider") {
            if grok && step == .bot {
                store.obSwitching = false
                go(.pair)
            } else if Ops.shared.failure("provider") != nil {
                store.obSwitching = false
            } else if Date().timeIntervalSince(store.obStepAt) > 12 {
                store.obSwitching = false
                Ops.shared.fail("provider", "尚未收到切换结果。请按 ⌘R 重新连接后检查。")
            }
        }
        if step == .call, grok, let device = watch, device.online,
           ["listening", "thinking", "speaking"].contains(device.mode) { store.obGrokActive = true }
        if step == .pair, let target = store.obTarget, watch == nil,
           !store.snap.trusted.contains(where: { $0.device == target.uppercased() }),
           !Ops.shared.busy("deviceAccess") && Ops.shared.failure("deviceAccess") != nil {
            store.obTarget = nil
        }
    }

    static func test(_ device: Dev) {
        guard candidates.contains(where: { $0.id == device.id }) else { return }
        store.obTarget = device.id
        store.selectDevice(device.id)
        go(.call)
    }

    static func switchGrok() {
        guard !model.isInCall, grokReady, online, store.botMainFound else { return }
        if grok { go(.pair); return }
        store.obStepAt = Date()
        store.obSwitching = true
        store.setProvider("grokcall")
    }
}

extension PanelStore {
    func onboardEvent(_ name: String, _ obj: [String: Any]) {
        guard onboarding, Onboarding.step == .call, Onboarding.grok else { return }
        switch name {
        case "call_started":
            obSawCall = true
            obGrokActive = Onboarding.watch?.online == true
            obCallError = nil
            obMicOk = nil
        case "error": obCallError = obj["msg"] as? String ?? "Grok Bot 通话出错"
        case "mic": if obSawCall { obMicOk = obj["ok"] as? Bool }
        default: break
        }
    }
}
