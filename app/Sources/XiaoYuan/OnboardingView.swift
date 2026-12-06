// 首次引导（12-03）：新装 Jarvis 的人打开主窗口，先走这个向导。一屏一件事，像新 Mac 的开机设置：
//   欢迎 → 检查这台 Mac → 权限 → 选主 bot → 连手表 → 试通话 → 完成
// 已经满足的项也照样转一下再打勾（让人看到「检查过了」），不直接跳过；满足了自动进下一步，不满足就停在那一行给修复按钮。
// 什么时候显示：没走完过（UserDefaults onboarded）且启动时有一项不满足（含：没有在线的手表）；全都满足就记成走完，不打扰。
// 重新走一遍：设置窗口「首次引导」。
// 12-06 起专注 Seed：Seed 模式下没有 Grok Bot / BlackHole / 选主 bot，权限只剩日历，试通话看服务器听写到了一句话就算听到；Grok 那套留着，选了 Grok 模型才走。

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
    /// 接口不在了（以后的 macOS）就当允许：不然权限那步永远过不去；真没权限的话试通话会听不到 Grok（12-03 审查）
    static var status: Int { fn?("kTCCServiceAudioCapture" as CFString, nil) ?? 0 }

    /// 没问过：建一下全局截声再拆掉，系统就会弹窗问；拒绝过：只能去系统设置里开
    static func request() {
        if status == 1 {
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
    var optional = false    // 可选项（12-06 Codex）：没好也不卡引导，行里留着说明和按钮
}

@MainActor
enum Onboarding {
    static let key = "onboarded"
    static var done: Bool { UserDefaults.standard.bool(forKey: key) }

    /// 手表现在能不能说「Jarvis」叫醒（12-03 演示前固件里关了，只用左键；固件 audio_service.cc kWakeWordOn）。文案跟着它
    nonisolated static let wakeWordOn = false
    /// StopWatch / superbot 的唤醒词（12-06 superbot 换成 Alexa，固件 --wake-word wn9_alexa；产品名仍叫 Jarvis）
    nonisolated static let wakeWord = "Alexa"
    /// 现在连着的是不是 superbot（引导文案按设备写：superbot 开着语音唤醒，StopWatch 关着）
    static var isSuperbot: Bool { (watch?.info["model"] ?? "").lowercased().contains("superbot") || watch?.name == "superbot" }
    static var callHow: String { isSuperbot || wakeWordOn ? "说“\(wakeWord)”" : "按左键" }
    /// 设备名：连上了用它的名字，没连上叫「设备」
    static var devName: String { watch?.name ?? "设备" }

    enum Step: Int, CaseIterable { case welcome, mac, perms, bot, watch, call, done }
    /// 顶部「第 n 步，共 n 步」只数这几步；选主 bot 只有 Grok 模式才有
    static var titled: [Step] { grok ? [.mac, .perms, .bot, .watch, .call] : [.mac, .perms, .watch, .call] }
    static var grok: Bool { model.grokMode }
    /// 这一步的下一步 / 上一步（Seed 跳过选主 bot）
    static func next(_ s: Step) -> Step {
        let n = Step(rawValue: s.rawValue + 1) ?? .done
        return n == .bot && !grok ? .watch : n
    }
    static func prev(_ s: Step) -> Step? {
        guard let p = Step(rawValue: s.rawValue - 1) else { return nil }
        return p == .bot && !grok ? .perms : p
    }

    private static var store: PanelStore { PanelStore.shared }
    private static var model: AppModel { AppModel.shared }
    private static func has(_ id: String) -> Bool { model.problems.contains { $0.id == id } }

    // MARK: 每一项满不满足

    static var grokOk: Bool { !has("grok") && store.botsLoaded && store.botRosterOk && !store.botAll.isEmpty }
    static var mainOk: Bool { store.botMainFound }
    static var watch: Dev? { store.devices.first { $0.reachable } }
    static var testOk: Bool { store.obSawCall && store.obMicOk == true }

    static var macItems: [ObItem] {
        let server: ObItem = {
            if model.serverReachable { return ObItem(title: "Jarvis 服务器", why: "", ok: true, icon: "server.rack") }
            if ServerHost.notInApplications {
                return ObItem(title: "Jarvis 服务器", why: "请先退出 Jarvis，将它拖到“应用程序”文件夹，然后从“应用程序”中打开。", ok: false, icon: "server.rack")
            }
            if ServerHost.installing {
                return ObItem(title: "Jarvis 服务器", why: "正在安装…", ok: false, icon: "server.rack", waiting: true)
            }
            if let err = ServerHost.installError {
                return ObItem(title: "Jarvis 服务器", why: err, ok: false,
                              fix: ("重试", { ServerHost.installIfNeeded { NSLog("服务器：\($0)") } }), icon: "server.rack")
            }
            if ServerHost.mode == .none && !ServerHost.bundledInstalled {
                return ObItem(title: "Jarvis 服务器", why: "此 App 中未包含服务器。请使用完整安装包重新安装。", ok: false, icon: "server.rack")
            }
            if ServerHost.agent.status == .requiresApproval {
                return ObItem(title: "Jarvis 服务器", why: "前往“系统设置”>“通用”>“登录项”，然后打开 Jarvis。", ok: false,
                              fix: ("打开“登录项”设置", { model.openLoginItemsSettings() }), icon: "server.rack")
            }
            // 刚装好 / 刚开 App 时服务器要十几秒才起来：先转圈，40 秒还没好再给「重启服务器」（12-06 验收：一上来就摆按钮像出了错）
            if Date().timeIntervalSince(store.obStepAt) < 40 {
                return ObItem(title: "Jarvis 服务器", why: "正在启动…", ok: false, icon: "server.rack", waiting: true)
            }
            return ObItem(title: "Jarvis 服务器", why: "启动时间较长。", ok: false, fix: ("重启服务器", { model.perform(.restartServer) }), icon: "server.rack", op: "server")
        }()
        let firewall = ObItem(title: "防火墙", why: "防火墙可能会阻止设备连接。前往“系统设置”>“网络”>“防火墙”>“选项”，允许 python3.10 传入连接，或关闭防火墙。",
                              ok: store.obFirewallOk, fix: ("打开“防火墙”设置", {
                                  NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Network-Settings.extension?Firewall")!)
                              }), icon: "shield")
        let sleep = ObItem(title: "防止睡眠", why: "Mac 睡眠时设备无法连接。合上盖子仍会睡眠。", ok: model.sleepBlocked, icon: "moon.zzz")
        guard grok else { return [server, firewall, sleep] }
        return [
            server,
            ObItem(title: "Grok Bot", why: has("grok") ? "通话需要 Grok Bot 保持打开，被其他窗口遮挡不影响。" : "请打开并登录 Grok Bot。",
                   ok: grokOk, fix: has("grok") ? ("打开 Grok Bot", { model.perform(.openGrokBot) }) : nil, icon: "app.badge", op: "grok"),
            firewall,
            ObItem(title: "虚拟声卡 BlackHole", why: "请在“终端”中运行 brew install --cask blackhole-2ch，然后运行 sudo killall coreaudiod。",
                   ok: !has("blackhole"), fix: ("拷贝命令", {
                       NSPasteboard.general.clearContents()
                       NSPasteboard.general.setString("brew install --cask blackhole-2ch && sudo killall coreaudiod", forType: .string)
                   }), icon: "waveform"),
        ]
    }

    static var permItems: [ObItem] {
        let cal = ObItem(title: "日历", why: "用于回答日程相关的问题。", ok: !has("calendar"), fix: ("允许", { model.perform(.calendar) }), icon: "calendar")
        guard grok else { return [cal] + lightItems + [codexItem] }
        let cap = store.obAudioCapture
        return [
            ObItem(title: "辅助功能", why: "控制 Grok Bot 启停通话", ok: !has("ax"), fix: ("打开“系统设置”", { model.perform(.accessibility) }), icon: "accessibility"),
            ObItem(title: "麦克风", why: "设备声音经虚拟声卡 BlackHole 传给 Grok Bot，系统会将其识别为麦克风。", ok: !has("mic"), fix: ("允许", { model.perform(.microphone) }), icon: "mic"),
            ObItem(title: "系统录音", why: "转发 Grok Bot 声音给设备", ok: cap == 0 || testOk,
                   fix: (cap == 1 ? "打开“系统设置”" : "允许", { AudioCapturePerm.request() }), icon: "speaker.wave.2"),
        ]
    }

    // MARK: 灯光秀（12-06）：服务器 lightShow.py 用 AppleScript 控制 Chrome 里的控制台网页，三样都要在新 Mac 上手动开一次

    static let chromeID = "com.google.Chrome"
    static var chromeInstalled: Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: chromeID) != nil }

    // Chrome「允许 Apple 事件中的 JavaScript」不在 App 里查：读 Chrome 的 Preferences 会被系统挡（12-06 实测，终端能读、App 里读不到）。
    // 由「打开控制台」那一下检查：服务器真的去控制 Chrome，没开的话回原因，红字显示在这一行下面

    static var lightItems: [ObItem] {
        let chrome = ObItem(title: "Google Chrome", why: "灯光秀控制台在 Chrome 中运行。", ok: chromeInstalled,
                            fix: ("下载 Chrome", { NSWorkspace.shared.open(URL(string: "https://www.google.com/chrome/")!) }), icon: "globe",
                            optional: true)   // 12-06 审查：灯光秀不是通话必需，卡住不能挡后面连设备
        let show = ObItem(title: "灯光秀控制台", why: "先在 Chrome 中选取“显示”>“开发者”>“允许 Apple 事件中的 JavaScript”。打开控制台时，如果系统询问是否允许控制 Google Chrome，点按“好”；然后在控制台网页上打开一次麦克风并点按“允许”。",
                          ok: UserDefaults.standard.bool(forKey: "ob.lightShowOk"),
                          fix: ("打开控制台", {
                              Ops.shared.run("lightshow", running: "正在打开…", done: "已打开") {
                                  try await Net.post("api/panel/action", ["action": "light_show_check"], timeout: 40)
                                  UserDefaults.standard.set(true, forKey: "ob.lightShowOk")
                              }
                          }), icon: "lightbulb", op: "lightshow", optional: true)
        return [chrome, show]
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
    /// 登录过 = ~/.codex/auth.json 在（codex login 写的）
    static var codexLoggedIn: Bool {
        FileManager.default.fileExists(atPath: FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/auth.json").path)
    }

    static var codexItem: ObItem {
        let title = "Codex（可选）"
        guard codexBin != nil else {
            return ObItem(title: title, why: "用于完成常用指令以外的电脑操作。安装 Codex App 并登录 ChatGPT 账户。", ok: false,
                          fix: ("下载 Codex", { NSWorkspace.shared.open(URL(string: "https://openai.com/codex/")!) }),
                          icon: "terminal", optional: true)
        }
        guard codexLoggedIn else {
            if let app = codexApp {
                return ObItem(title: title, why: "Codex 未登录。打开 Codex 并登录 ChatGPT 账户。", ok: false,
                              fix: ("打开 Codex", { NSWorkspace.shared.open(app) }), icon: "terminal", optional: true)
            }
            return ObItem(title: title, why: "Codex 未登录。请在“终端”中运行 codex login。", ok: false,
                          fix: ("拷贝命令", {
                              NSPasteboard.general.clearContents()
                              NSPasteboard.general.setString("codex login", forType: .string)
                          }), icon: "terminal", optional: true)
        }
        return ObItem(title: title, why: codexApp == nil ? "已安装命令行版本；需要操作界面时，请安装 Codex App。" : "", ok: true,
                      icon: "terminal", optional: true)
    }

    /// 防火墙开着、又没放行服务器用的 python → 手表连不进来（12-03 审查）。在后台线程跑 socketfilterfw，结果放 store
    static func checkFirewall() {
        let py: String = {
            if ServerHost.legacyLoaded {
                let venv = FileManager.default.homeDirectoryForCurrentUser
                    .appending(path: "Library/Application Support/xiaozhi/server/main/xiaozhi-server/.venv/bin/python").path
                return (try? FileManager.default.destinationOfSymbolicLink(atPath: venv)).map {
                    URL(fileURLWithPath: $0, relativeTo: URL(fileURLWithPath: venv).deletingLastPathComponent()).resolvingSymlinksInPath().path
                } ?? venv
            }
            return ServerHost.bundledServer.appending(path: "python/bin/python3.10").path
        }()
        Task.detached {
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
            let on = run(["--getglobalstate"]).contains("enabled")
            let ok = !on || run(["--getappblocked", py]).contains("permitted")
            await MainActor.run { PanelStore.shared.obFirewallOk = ok }
        }
    }

    // MARK: 开始 / 结束

    /// 启动后服务器数据到了（或等了 4 秒）调一次：没走完过就看是不是全都满足，满足记成走完，不满足显示引导
    static func decide() {
        guard !store.onboardDecided else { return }
        store.onboardDecided = true
        if done { return }
        let allGood = model.serverReachable && model.problems.isEmpty && (!grok || store.botMainFound) && watch != nil
        if allGood { UserDefaults.standard.set(true, forKey: key) } else { start() }
    }

    static func start() {
        store.onboardDecided = true
        store.pickerShown = false
        store.onboarding = true
        // 中途退出过：接着上次那一步走（12-03 审查）
        let saved = Step(rawValue: UserDefaults.standard.integer(forKey: "onboardStep")) ?? .welcome
        go(saved == .done ? .welcome : saved)
        checkFirewall()
        Task { await store.loadBots() }
    }

    static func finish() {
        store.obTask?.cancel()
        UserDefaults.standard.removeObject(forKey: "onboardStep")
        UserDefaults.standard.set(true, forKey: key)
        store.onboarding = false
    }

    // MARK: 换步：每一步进来时跑它自己的那段（转圈、等条件、自动下一步）

    static func go(_ step: Step) {
        store.obTask?.cancel()
        store.obActive = 0
        store.obRevealed = 0
        store.obStalled = false
        store.obWatchFound = false
        store.obCallDone = false
        store.obWatchSlow = false
        store.obStepAt = Date()
        if step == .call {
            store.obSawCall = false; store.obMicOk = nil; store.obCallError = nil; store.obCallAt = nil
            // 在「连手表」那步就按键接通了：那一通也算（原来进这步时清零，要挂断再打一次）。麦克风结果已经错过，15 秒后照常放行
            if model.isInCall { store.obSawCall = true; store.obCallAt = Date() }
        }
        if step == .mac { checkFirewall() }
        UserDefaults.standard.set(step.rawValue, forKey: "onboardStep")
        withAnimation(Motion.swap) { store.obStep = step.rawValue }
        store.obTask = Task { @MainActor in
            do {
                switch step {
                case .mac: try await runList { macItems }; try await pause(0.5); go(.perms)
                case .perms:
                    try await runList { permItems }
                    // 可选项（Codex）没好：停在这一步让人看到那一行，点「继续」再走（12-06）
                    if permItems.allSatisfy(\.ok) { try await pause(0.5); go(next(.perms)) }
                case .watch:
                    try await pause(1.0)                                 // 已经在线也先「找」一下
                    let since = Date()
                    while watch == nil {
                        if !store.obWatchSlow && Date().timeIntervalSince(since) > 60 { withAnimation(Motion.swap) { store.obWatchSlow = true } }
                        try await pause(0.5)
                    }
                    withAnimation(Motion.swap) { store.obWatchFound = true }
                    try await pause(1.4); go(.call)
                case .call:
                    while !testOk {
                        if !grok { seedCallTick(); try await pause(0.5); continue }
                        // 接通了，但 15 秒都读不到 Grok Bot 用的麦克风（接线桥只查 10 秒）：不卡在这，当作通过（12-03 审查）
                        if store.obSawCall, store.obMicOk == nil, let at = store.obCallAt, Date().timeIntervalSince(at) > 15 { store.obMicOk = true }
                        try await pause(0.5)
                    }
                    withAnimation(Motion.swap) { store.obCallDone = true }
                    try await pause(1.6); go(.done)
                default: break
                }
            } catch {}   // 换步 / 关掉时取消
        }
    }

    static func back() {
        guard let cur = Step(rawValue: store.obStep), let p = prev(cur) else { return }
        go(p)
    }

    /// Seed 试通话：手表进了通话（聆听 / 思考 / 说话）= 接通；这一步开始后服务器听写到一句「我说的」= 听到了
    private static func seedCallTick() {
        if !store.obSawCall, store.devices.contains(where: { $0.online && ["listening", "thinking", "speaking"].contains($0.mode) }) {
            store.obSawCall = true
            if store.obCallAt == nil { store.obCallAt = Date() }
        }
        if store.snap.lastUserChat > store.obStepAt.timeIntervalSince1970 {
            store.obSawCall = true
            store.obMicOk = true
        }
    }

    /// 清单：一行一行看，每行至少转 0.6 秒再打勾；不满足就停在那一行，等它满足
    private static func runList(_ items: @escaping () -> [ObItem]) async throws {
        let n = items().count
        for i in 0..<n {
            store.obActive = i
            try await pause(0.6)
            if !items()[i].ok && !items()[i].optional {
                withAnimation(Motion.swap) { store.obStalled = true }
                var n = 0
                while !items()[i].ok {
                    try await pause(0.5)
                    // 防火墙只在进这一步时查过一次：用户去系统设置放行了也不会自己打勾。卡着时每 2 秒重查
                    n += 1
                    if n % 4 == 0 && !store.obFirewallOk { checkFirewall() }
                }
                store.obStalled = false
            }
            withAnimation(Motion.swap) { store.obRevealed = i + 1 }
        }
        store.obActive = n
    }

    private static func pause(_ s: Double) async throws { try await Task.sleep(for: .seconds(s)) }
}

// MARK: - 向导界面（12-06 重做：整窗、居中一栏；上面设备原表情，下面标题、说明、这一步的内容，最下面一个主按钮）

struct OnboardingView: View {
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }   // 不用 @Environment：离屏截图读它会崩
    private var store: PanelStore { PanelStore.shared }
    private var step: Onboarding.Step { Onboarding.Step(rawValue: store.obStep) ?? .welcome }

    var body: some View {
        GeometryReader { geo in
            let face = min(Onb.face, max(Onb.faceMin, geo.size.height - 652))
            ZStack {
                C.bg
                VStack(spacing: 0) {
                    topBar.padding(.top, Space.pageTop).padding(.horizontal, Space.page)
                    Spacer(minLength: Space.l)
                    hero(face)
                    VStack(spacing: Space.s) {
                        Text(head.0)
                            .font(.system(size: Onb.title, weight: .medium)).tracking(-0.5)
                            .foregroundStyle(C.fg)
                        Text(head.1)
                            .font(.system(size: 13)).foregroundStyle(C.fg2)
                            .multilineTextAlignment(.center).lineLimit(2)
                            .frame(height: 36, alignment: .top)
                    }
                    .padding(.top, Space.xl)
                    .id("head-\(step.rawValue)")
                    .transition(swapIn)
                    content
                        .id(step)
                        .transition(swapIn)
                        .frame(width: Onb.col, height: Onb.body, alignment: .top)
                        .padding(.top, Space.l)
                    Spacer(minLength: Space.l)
                    footer.padding(.bottom, Space.xl)
                }
                .frame(maxWidth: .infinity)
                .animation(Motion.swap, value: step)
            }
        }
        .onAppear { Task { await store.loadBots() } }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            store.obAudioCapture = AudioCapturePerm.status
            if Onboarding.grok, !store.botMainFound || store.botAll.isEmpty { Task { await store.loadBots() } }
        }
    }

    /// 换步：新内容淡入并上移 8pt；「减少动态效果」时只淡入淡出
    private var swapIn: AnyTransition {
        reduce ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity)
    }

    /// 左上「返回」（内容区里，不放进系统标题栏那一行）+ 中间进度点；两边等宽，点正好居中
    private var topBar: some View {
        let canBack = step != .welcome && step != .done
        return HStack {
            Button { Onboarding.back() } label: {
                HStack(spacing: Space.xs) {
                    Image(systemName: "chevron.left").font(.system(size: 13, weight: .medium))
                    Text("返回").font(.system(size: 13))
                }
                .foregroundStyle(C.fg2).contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .opacity(canBack ? 1 : 0).disabled(!canBack)
            .frame(width: 80, alignment: .leading)
            Spacer()
            dots
            Spacer()
            Color.clear.frame(width: 80, height: 1)
        }
        .frame(height: 20)
    }

    /// 进度点：做完的实心、现在这步拉长成胶囊、没到的浅灰（欢迎不亮、完成全亮）
    private var dots: some View {
        let steps = Onboarding.titled
        let cur = steps.firstIndex(of: step) ?? (step == .done ? steps.count : -1)
        return HStack(spacing: 6) {
            ForEach(0..<steps.count, id: \.self) { i in
                Capsule()
                    .fill(i <= cur ? C.fg : C.fill2)
                    .frame(width: i == cur ? 18 : 6, height: 6)
            }
        }
        .animation(Motion.swap, value: cur)
        .accessibilityElement().accessibilityLabel(cur >= 0 && cur < steps.count ? "第 \(cur + 1) 步，共 \(steps.count) 步" : "首次引导")
    }

    /// 主角：设备原表情 + 一圈很淡的光（深色下黑球才看得清）
    private func hero(_ size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [C.fg.opacity(0.07), C.fg.opacity(0)], center: .center,
                                     startRadius: size * 0.45, endRadius: size * 0.95))
                .frame(width: size * 1.9, height: size * 1.9)
            LiveFace(id: "onboarding", state: faceState, size: size)
                .overlay(Circle().strokeBorder(C.cardEdge, lineWidth: 1))
        }
        .frame(height: size * 1.2)
    }

    /// 表情跟着步骤走：检查时在想、卡住好奇、等设备转圈、连上开心、测试通话照设备此刻的状态
    private var faceState: String {
        switch step {
        case .welcome: return "idle"
        case .mac, .perms: return store.obStalled ? "curious" : "thinking"
        case .bot: return "curious"
        case .watch: return store.obWatchFound ? "happy" : "orbit"
        case .call:
            if store.obCallDone { return "happy" }
            return Onboarding.watch.map { Face.state(of: $0) } ?? "idle"
        case .done: return "happy"
        }
    }

    private var head: (String, String) {
        switch step {
        case .welcome: return ("你好，我是 Jarvis", "只需几步，即可在这台 Mac 上设置 Jarvis。")
        case .mac: return ("检查 Mac", "Jarvis 服务器在这台 Mac 上运行。")
        case .perms: return ("开启权限", Onboarding.grok ? "用于回答日程相关的问题。" : "用于回答日程相关的问题和控制灯光秀。")
        case .bot: return ("选择主 bot", "叫醒时默认接通")
        case .watch: return ("连接设备", "设备需要与 Mac 连接同一 Wi‑Fi。")
        case .call: return ("测试通话", store.obCallDone ? "" : "\(Onboarding.callHow)，然后说一句话。")
        case .done: return ("设置完成", "\(Onboarding.callHow)即可通话。")
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome: WelcomeStep()
        case .mac: ListStep(items: Onboarding.macItems)
        case .perms: ListStep(items: Onboarding.permItems)
        case .bot: BotStep()
        case .watch: WatchStep()
        case .call: CallStep()
        case .done: DoneStep()
        }
    }

    /// 底部：一个主按钮居中；下面「以后再说」（完成页不显示，但占位不跳）
    private var footer: some View {
        let (title, ok, go): (String, Bool, () -> Void) = {
            switch step {
            case .welcome: return ("开始设置", true, { Onboarding.go(.mac) })
            case .mac: return ("继续", Onboarding.macItems.allSatisfy(\.ok), { Onboarding.go(.perms) })
            case .perms: return ("继续", Onboarding.permItems.allSatisfy { $0.ok || $0.optional }, { Onboarding.go(Onboarding.next(.perms)) })
            case .bot: return ("继续", Onboarding.mainOk, { Onboarding.go(.watch) })
            case .watch: return ("继续", Onboarding.watch != nil, { Onboarding.go(.call) })
            case .call: return ("继续", Onboarding.testOk, { Onboarding.go(.done) })
            case .done: return ("开始使用", true, { Onboarding.finish() })
            }
        }()
        return VStack(spacing: Space.m) {
            PillButton(title: title, kind: .primary, height: Onb.cta, hPad: Onb.ctaPad, disabled: !ok, action: go)
            // 12-06 审查：原来每一步的「以后再说」都直接结束整个引导，后面连设备、试通话也一起没了 → 只跳过这一步
            Button(step == .welcome ? "以后再说" : "跳过") {
                step == .welcome ? Onboarding.finish() : Onboarding.go(Onboarding.next(step))
            }
                .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(C.fg2)
                .opacity(step == .done ? 0 : 1).disabled(step == .done)
        }
    }
}

/// 引导里的一张分组卡（圆角 12、细边、白底），行之间分隔线缩进到文字
private struct ObCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Rectangle().fill(C.line).frame(height: 1).padding(.leading, Space.l + Onb.tile + Space.m) }
                    row
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: Radius.tray, style: .continuous).fill(C.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.tray, style: .continuous).strokeBorder(C.cardEdge, lineWidth: 1))
    }
}

/// 行首图标块：浅灰圆角方块里一个 SF Symbol
private struct ObTile: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol).font(.system(size: 13, weight: .medium)).foregroundStyle(C.fg)
            .frame(width: Onb.tile, height: Onb.tile)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(C.fill))
    }
}

// MARK: 欢迎：Jarvis 能做什么（三行，不打勾）

private struct WelcomeStep: View {
    var body: some View {
        ObCard {
            row("waveform", "叫醒设备，直接对话")
            row("magnifyingglass", "查找信息、管理日程")
            row("text.bubble", "在 Mac 上查看对话记录")
        }
    }
    private func row(_ icon: String, _ text: String) -> some View {
        HStack(spacing: Space.m) {
            ObTile(symbol: icon)
            Text(text).font(.system(size: 13)).foregroundStyle(C.fg)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l)
        .frame(minHeight: Onb.row)
    }
}

// MARK: 清单（检查 Mac、权限）

private struct ListStep: View {
    let items: [ObItem]
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        ObCard {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in row(i, item) }
        }
    }

    private func row(_ i: Int, _ item: ObItem) -> some View {
        let done = i < store.obRevealed
        let active = i == store.obActive && !done
        let stalled = active && store.obStalled
        return HStack(alignment: .center, spacing: Space.m) {
            ObTile(symbol: item.icon).opacity(done || active ? 1 : 0.5)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.system(size: 13)).foregroundStyle(done || active ? C.fg : C.fg2)
                if stalled {
                    Text(item.why).font(.system(size: 11)).foregroundStyle(C.fg2)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    if let op = item.op {
                        if Ops.shared.busy(op) {
                            Text(op == "server" ? "正在重启…" : "正在打开…").font(.system(size: 11)).foregroundStyle(C.fg2)
                        } else if let why = Ops.shared.failure(op) {
                            Text(why).font(.system(size: 11)).foregroundStyle(C.danger).textSelection(.enabled)
                        }
                    }
                } else if active {
                    Text("正在检查…").font(.system(size: 11)).foregroundStyle(C.fg2)
                } else if done && item.optional && !item.why.isEmpty {
                    Text(item.why).font(.system(size: 11)).foregroundStyle(C.fg2)
                        .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                }
            }
            Spacer(minLength: Space.m)
            ZStack {
                if done && item.optional && !item.ok, let fix = item.fix {
                    PillButton(title: fix.0, action: fix.1)
                } else if done && item.optional && !item.ok {
                    Image(systemName: "minus.circle").font(.system(size: 17)).foregroundStyle(C.fg2)
                } else if done {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(C.ok)
                        .transition(.scale(scale: 0.6).combined(with: .opacity))
                } else if stalled && item.waiting {
                    ProgressView().controlSize(.small)
                } else if stalled, let fix = item.fix {
                    PillButton(title: fix.0, action: fix.1)
                } else if stalled {
                    Image(systemName: "exclamationmark.circle.fill").font(.system(size: 17)).foregroundStyle(C.warn)
                } else if active {
                    ProgressView().controlSize(.small)
                }
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.vertical, Space.m)
        .frame(minHeight: Onb.row)
    }
}

// MARK: 选主 bot

private struct BotStep: View {
    private var store: PanelStore { PanelStore.shared }
    private let cols = Array(repeating: GridItem(.flexible(), spacing: Space.s), count: 4)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.botAll.isEmpty, let err = store.botsError {
                // 服务器挂了 / 重启中：别一直转圈（12-03 审查）
                HStack(spacing: Space.s) {
                    Text("无法读取 bot：\(err)").font(.system(size: 12)).foregroundStyle(C.danger)
                    Spacer()
                    PillButton(title: "重启服务器") { AppModel.shared.perform(.restartServer) }
                }
            } else if store.botAll.isEmpty {
                HStack(spacing: Space.s) {
                    ProgressView().controlSize(.small)
                    Text("正在读取 bot…").font(.system(size: 12)).foregroundStyle(C.fg2)
                }
            } else {
                LazyVGrid(columns: cols, spacing: Space.s) {
                    ForEach(shown) { b in tile(b) }
                    if !rest.isEmpty { more }
                }
                if store.botMainSaving {
                    Text("正在保存…").font(.system(size: 12)).foregroundStyle(C.fg2).padding(.top, Space.s)
                } else if let e = store.botMainError {
                    Text("无法选取：\(e)").font(.system(size: 12)).foregroundStyle(C.danger).padding(.top, Space.s)
                }
            }
        }
    }

    /// 格子最多 12 格：超过时放 11 个 + 「更多」下拉（12-03 审查：原来多出来的看不到也选不了）。选中的那个总在格子里
    private var shown: [BotItem] {
        let all = store.botAll
        guard all.count > 12 else { return all }
        var head = Array(all.prefix(11))
        if let cur = all.first(where: { $0.key == store.botMainKey }), !head.contains(cur) { head[10] = cur }
        return head
    }
    private var rest: [BotItem] { store.botAll.filter { b in !shown.contains(b) } }

    private var more: some View {
        Menu {
            ForEach(rest) { b in Button(b.name) { store.setMainBot(b.key) } }
        } label: {
            VStack(spacing: Space.s) {
                Image(systemName: "ellipsis").font(.system(size: 13, weight: .medium)).foregroundStyle(C.fg2)
                    .frame(width: 36, height: 36).background(Circle().fill(C.fill))
                Text("更多 \(rest.count) 个").font(.system(size: 12)).foregroundStyle(C.fg2).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, Space.m)
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(C.cardEdge, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
    }

    private func tile(_ b: BotItem) -> some View {
        let on = store.botMainFound && store.botMainKey == b.key
        return Button { store.setMainBot(b.key) } label: {
            VStack(spacing: Space.s) {
                BotAvatar(color: b.color, size: 36)
                Text(b.name).font(.system(size: 12)).foregroundStyle(C.fg).lineLimit(1)
            }
            .frame(maxWidth: .infinity).padding(.vertical, Space.m)
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(on ? C.fg : C.cardEdge, lineWidth: on ? 1.5 : 1))   // 选中 = 只描 1.5 深色边，不垫灰（和模型卡、表情格一样，12-05）
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .animation(Motion.hover, value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: 连接设备

private struct WatchStep: View {
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }   // 不用 @Environment：离屏截图读它会崩
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        VStack(spacing: Space.l) {
            ObCard {
                row("qrcode", "设备开机后显示“添加 Wi‑Fi”二维码")
                row("iphone", "用手机扫描二维码，连接设备")
                row("wifi", "在网页中选取与 Mac 相同的 Wi‑Fi 并输入密码")
            }
            HStack(spacing: Space.s) {
                if store.obWatchFound {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(C.ok)
                    Text("已连接：\(Onboarding.devName)").font(.system(size: 12)).foregroundStyle(C.fg)
                } else {
                    Pulse(reduce: reduce)
                    Text(store.obWatchSlow ? "无法连接设备。请重启设备；设备仅支持 2.4GHz Wi‑Fi，无法连接 5GHz 和访客网络。" : "正在等待连接…")
                        .font(.system(size: 12)).foregroundStyle(C.fg2)
                }
            }
        }
    }

    private func row(_ icon: String, _ text: String) -> some View {
        HStack(spacing: Space.m) {
            ObTile(symbol: icon)
            Text(text).font(.system(size: 13)).foregroundStyle(C.fg).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l)
        .frame(minHeight: Onb.row)
    }
}

/// 等待时的呼吸圆点
private struct Pulse: View {
    let reduce: Bool
    var body: some View {
        TimelineView(.animation(paused: reduce)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let k = reduce ? 1 : 0.5 + 0.5 * sin(t * 3)
            Circle().fill(C.now).frame(width: 8, height: 8).opacity(0.35 + 0.65 * k)
        }
        .frame(width: 14, height: 14)
    }
}

// MARK: 测试通话：主角表情就是设备此刻的样子，这里只放一行状态

private struct CallStep: View {
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }   // 不用 @Environment：离屏截图读它会崩
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        VStack(spacing: Space.m) {
            if store.obCallDone {
                HStack(spacing: Space.s) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(C.ok)
                    Text(Onboarding.grok ? "Grok Bot 听到了" : "Jarvis 听到了").font(.system(size: 17, weight: .medium)).foregroundStyle(C.fg)
                }
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            } else {
                HStack(spacing: Space.s) {
                    Pulse(reduce: reduce)
                    Text(store.obSawCall ? "已接通" : "正在等待通话…").font(.system(size: 13)).foregroundStyle(C.fg)
                }
                .padding(.horizontal, Space.l).frame(height: Ctl.h)
                .background(Capsule().fill(C.fill))
                if !hint.isEmpty {
                    Text(hint).font(.system(size: 12))
                        .foregroundStyle(store.obMicOk == false || store.obCallError != nil ? C.danger : C.fg2)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.l)
    }

    private var hint: String {
        if let e = store.obCallError, !store.obSawCall { return "未接通：\(e)。处理后请\(Onboarding.callHow)再试。" }
        if store.obMicOk == false { return "请将 Grok Bot 麦克风更改为 BlackHole 2ch 后重试。" }
        if store.obSawCall { return Onboarding.grok ? "正在检查麦克风…" : "正在等待语音…" }
        return ""
    }
}

// MARK: 完成

private struct DoneStep: View {
    private var store: PanelStore { PanelStore.shared }
    var body: some View {
        ObCard {
            line("desktopcomputer", "Mac 已就绪")
            line("lock.open", "权限已开启")
            if Onboarding.grok { line("person.crop.circle", "主 bot：\(store.botMain)") }
            line("dot.radiowaves.left.and.right", "设备：\(Onboarding.devName)")
        }
    }
    private func line(_ icon: String, _ text: String) -> some View {
        HStack(spacing: Space.m) {
            ObTile(symbol: icon)
            Text(text).font(.system(size: 13)).foregroundStyle(C.fg)
            Spacer(minLength: 0)
            Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(C.ok)
        }
        .padding(.horizontal, Space.l)
        .frame(minHeight: Onb.row)
    }
}

extension PanelStore {
    /// 接线桥的事件（Monitor 转过来）：引导开着时记下「接通过」和「麦克风对不对」
    func onboardEvent(_ name: String, _ obj: [String: Any]) {
        guard onboarding else { return }
        switch name {
        case "call_started":
            obSawCall = true
            obCallError = nil
            if obCallAt == nil { obCallAt = Date() }
        case "error": obCallError = obj["msg"] as? String ?? "Grok Bot 通话出错"
        case "mic": obMicOk = obj["ok"] as? Bool
        default: break
        }
    }
}
