// App 的状态：接线桥在干什么、各项前提是否满足、开机自启。

import AppKit
import AVFoundation
import BridgeCore
import Foundation
import Observation
import ServiceManagement

/// 服务器是否在跑：问一下后台状态接口
let panelURL = URL(string: "http://127.0.0.1:8003/api/panel/state")!

/// 一项前提检查：没满足时在窗口顶部列出来，带一个修复按钮
struct Check: Identifiable, Equatable {
    enum Fix: Equatable { case openGrokBot, restartServer, accessibility, microphone, calendar, chooseMainBot, none }
    let id: String
    let title: String
    let detail: String
    let fix: Fix
}

@MainActor
@Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var bridgeState: BridgeState = .starting
    private(set) var problems: [Check] = []
    private(set) var serverReachable = false
    private(set) var recovery: ServiceRecovery = .starting
    private(set) var calendarAllowed = CalendarService.hasAccess
    private var serviceStart = Date()
    private var hasConnected = false
    private var startupGrace: TimeInterval { ServerHost.bundledInstalled && !ServerHost.useLegacy ? 150 : 40 }
    var recoveryDetail: String { ServerHost.installError ?? recovery.detail }
    private(set) var loginItemStatus: SMAppService.Status = SMAppService.mainApp.status
    private(set) var loginItemError: String? = nil   // 改「登录时打开」失败的原因（原来只写 NSLog，开关自己弹回去）

    private let bridge = Bridge(port: 47800)
    private var timer: Timer?
    private var serverFails = 0
    private var refreshCount = 0
    /// 12-06：App 开着就不让 Mac 自己睡（服务器在 Mac 上，睡了设备就连不上）。只拦闲置睡眠，不改系统设置；屏幕照常熄，合盖照常睡
    private(set) var sleepBlocked = false
    private var sleepActivity: NSObjectProtocol?

    private init() {
        bridge.onState = { state in
            Task { @MainActor in AppModel.shared.bridgeState = state }
        }
        bridge.onEvent = { obj in
            Task { @MainActor in Monitor.shared.bridgeEvent(obj) }
        }
    }

    /// App 启动时调一次
    func start() {
        guard !ServerHost.notInApplications else {
            recovery = .moveApp
            return
        }
        bridge.start()
        sleepActivity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled], reason: "Jarvis 服务器需要 Mac 保持唤醒")
        sleepBlocked = sleepActivity != nil
        CalendarService.shared.onLog = { NSLog("%@", $0) }
        CalendarService.shared.start()   // 12-04：服务器 / Codex 问日程走 127.0.0.1:47801
        Monitor.shared.start()
        PanelStore.shared.startConnection()
        firstLaunchLoginItem()
        if ServerHost.needsInstall {
            ServerHost.installIfNeeded { message in
                self.serviceStart = Date()
                NSLog("服务器：\(message)")
            }
        } else if let msg = ServerHost.ensureRegistered() { NSLog("服务器：\(msg)") }
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
            Task { @MainActor in await AppModel.shared.refresh() }
        }
    }

    // MARK: 状态文字和图标

    var statusText: String {
        if !serverReachable { return recovery.title }
        if let p = problems.first { return p.title }
        if !grokMode { return isInCall ? "正在通话" : "待机中" }
        switch bridgeState {
        case .starting: return "正在启动…"
        case .waitingForServer, .idle: return "待机中"
        case .inCall(let bot): return "正在和\(bot)通话"
        case .problem(let msg): return msg
        }
    }

    /// 网页侧栏状态卡里的一行短字
    var shortStatus: String {
        if !serverReachable { return recovery.title }
        if let p = problems.first { return p.title }
        if !grokMode { return isInCall ? "正在通话" : "待机中" }
        switch bridgeState {
        case .starting: return "正在启动…"
        case .waitingForServer, .idle: return "待机中"
        case .inCall(let bot): return "正在和\(bot)通话"
        case .problem: return "Grok Bot 通话出错"
        }
    }

    /// 顶部状态图标（SF Symbol，系统按模板图渲染）
    /// 菜单栏图标的状态（画法在 StatusIcon）
    var statusIcon: StatusIcon.State {
        if !problems.isEmpty { return .problem }
        if !grokMode { return isInCall ? .inCall : .idle }
        switch bridgeState {
        case .inCall: return .inCall
        case .problem: return .problem
        default: return .idle
        }
    }

    /// 12-06 起专注 Seed：Grok Bot、BlackHole、辅助功能、麦克风、系统录音、锁屏这些只有选了 Grok 模型才要
    var grokMode: Bool { PanelStore.shared.snap.provider == "grokcall" }

    var isInCall: Bool {
        if case .inCall = bridgeState { return true }
        return PanelStore.shared.devices.contains { $0.online && ["listening", "thinking", "speaking"].contains($0.mode) }
    }

    // MARK: 前提检查

    func refresh() async {
        var list: [Check] = []
        // 连续两次（约 6 秒）探测失败才算没在运行：服务器忙的时候一次 1.5 秒超时就会让整个窗口换成「服务器没有运行」再换回来
        let probe = await Self.checkPanel()
        calendarAllowed = CalendarService.hasAccess
        let status = SMAppService.mainApp.status
        if loginItemStatus != status { loginItemStatus = status }
        serverFails = probe == .healthy ? 0 : serverFails + 1
        let reachable = probe == .healthy || (serverReachable && serverFails < 2 && probe == .offline)
        serverReachable = reachable
        if reachable {
            hasConnected = true
            if Ops.shared.failure("server") != nil { Ops.shared.clear("server") }
        } else {
            let wasWaitingForPermission: Bool
            if case .permission = recovery { wasWaitingForPermission = true } else { wasWaitingForPermission = false }
            if wasWaitingForPermission { serviceStart = Date(); hasConnected = false }
            let waiting = !hasConnected && Date().timeIntervalSince(serviceStart) < startupGrace
            recovery = ServerHost.diagnosis(conflict: probe == .conflict, warmingUp: waiting)
            if !recovery.isWaiting {
                list.append(Check(id: "server", title: recovery.title, detail: recoveryDetail, fix: .restartServer))
            }
        }
        let grok = grokMode
        if grok, NSRunningApplication.runningApplications(withBundleIdentifier: grokBundleID).isEmpty {
            list.append(Check(id: "grok", title: "Grok Bot 未打开",
                              detail: "通话需要 Grok Bot 保持打开，被遮挡不影响，最小化或隐藏会自动还原。", fix: .openGrokBot))
        }
        if grok, !Audio.hasDevice(named: blackHoleName) {
            list.append(Check(id: "blackhole", title: "未安装虚拟声卡 BlackHole",
                              detail: "请安装 BlackHole 2ch，再重新打开 Jarvis。", fix: .none))
        }
        if grok, !AX.isTrusted {
            list.append(Check(id: "ax", title: "需要辅助功能权限",
                              detail: "控制 Grok Bot 启停通话", fix: .accessibility))
        }
        if grok, AVCaptureDevice.authorizationStatus(for: .audio) != .authorized {
            list.append(Check(id: "mic", title: "需要麦克风权限",
                              detail: "设备声音经虚拟声卡 BlackHole 传给 Grok Bot，系统会将其识别为麦克风。", fix: .microphone))
        }
        if grok, AX.screenLocked {
            list.append(Check(id: "lock", title: "Mac 已锁屏",
                              detail: "锁屏时无法通话，解锁后恢复。", fix: .none))
        }
        // 12-03 审查：走完引导后主 bot 在 Grok Bot 里被删了 → 叫醒时才报「通话出错」。每 30 秒看一次名单，提前说
        refreshCount += 1
        let store = PanelStore.shared
        if reachable && refreshCount % 10 == 1 { Task { await store.loadBots() } }
        if grok && Onboarding.done && store.botsLoaded && store.botRosterOk && !store.botAll.isEmpty && !store.botMainFound {
            list.append(Check(id: "mainbot", title: "找不到主 bot",
                              detail: "Grok Bot 中没有“\(store.botMain)”。请重新选取。", fix: .chooseMainBot))
        }
        if grok, case .problem(let msg) = bridgeState {
            list.append(Check(id: "bridge", title: "Grok Bot 通话出错", detail: msg, fix: .none))
        }
        if reachable { list += Self.networkChecks(store.devices, now: store.snap.now) }
        problems = list
        Monitor.shared.tick()
        loginItemStatus = SMAppService.mainApp.status
    }

    /// 12-03：Mac 换了 Wi‑Fi（自动加入了别的网络）时，设备找不到 Mac，看起来就是叫不醒。
    /// 设备 30 分钟内刚掉线、且它上次报的 IP 不在 Mac 任何一个网段里 → 提示不在同一网络（只提示，不自动换网络；不记事件、不算今天问题）
    static func networkChecks(_ devs: [Dev], now: Double) -> [Check] {
        let nets = macSubnets()
        guard !nets.isEmpty else { return [] }   // Mac 自己没联网：不是这条的问题
        // 同一个 Wi‑Fi 里的几台合成一条（superbot、StopWatch 一般在一起）
        var groups: [(key: String, names: [String], ip: String, ssid: String?)] = []
        // 12-06：只看 30 分钟内刚掉线的。原来 3 天内都算，关了机的设备（最后在别的 Wi‑Fi 用过）会一直报「不在同一网络」
        for d in devs where !d.reachable && d.lastContact > 0 && now - d.lastContact < 30 * 60 && !d.isTestDevice {
            guard let ipStr = d.info["ip"], let ip = ipv4(ipStr), ipStr != "127.0.0.1" else { continue }
            if nets.contains(where: { ip & $0.mask == $0.addr & $0.mask }) { continue }
            let ssid = d.info["ssid"].flatMap { $0.isEmpty ? nil : $0 }
            let key = ssid ?? ipStr
            if let i = groups.firstIndex(where: { $0.key == key }) { groups[i].names.append(d.name) }
            else { groups.append((key, [d.name], ipStr, ssid)) }
        }
        let mac = ipString(nets[0].addr)
        var out: [Check] = []
        for g in groups {
            let who = g.names.joined(separator: "、")
            let detail = g.ssid.map { "\(who) 在 Wi‑Fi“\($0)”，Mac 在 \(mac)。请将 Mac 连接到“\($0)”。" }
                ?? "\(who) 在 \(g.ip)，Mac 在 \(mac)。请将 Mac 连接到设备所在的 Wi‑Fi。"
            out.append(Check(id: "net-\(g.key)", title: "\(who) 与 Mac 不在同一网络", detail: detail, fix: .none))
        }
        return out
    }

    /// Mac 现在每个联网网卡的 IPv4 地址和子网掩码（不含本机回环）
    static func macSubnets() -> [(addr: UInt32, mask: UInt32)] {
        var out: [(UInt32, UInt32)] = []
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let i = p.pointee
            guard (Int32(i.ifa_flags) & IFF_UP) != 0, (Int32(i.ifa_flags) & IFF_LOOPBACK) == 0,
                  let a = i.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), let m = i.ifa_netmask else { continue }
            let addr = a.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            let mask = m.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
            if addr >> 16 == 0xA9FE { continue }   // 169.254.x.x：没拿到地址
            let name = String(cString: i.ifa_name)
            if ["utun", "awdl", "llw", "bridge", "anpi", "ap"].contains(where: { name.hasPrefix($0) }) { continue }   // VPN、隔空投送等，不是局域网
            out.append((addr, mask))
        }
        return out
    }

    static func ipv4(_ s: String) -> UInt32? {
        let p = s.split(separator: ".").compactMap { UInt32($0) }
        guard p.count == 4, p.allSatisfy({ $0 < 256 }) else { return nil }
        return p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]
    }

    static func ipString(_ v: UInt32) -> String { "\(v >> 24).\(v >> 16 & 255).\(v >> 8 & 255).\(v & 255)" }

    private enum PanelHealth { case healthy, offline, conflict }

    private static func checkPanel() async -> PanelHealth {
        var req = URLRequest(url: panelURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 2)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else { return .offline }
            if http.statusCode >= 500 { return .offline }
            return http.url == panelURL && ServiceRecovery.isPanel(data, code: http.statusCode) ? .healthy : .conflict
        } catch { return .offline }
    }

    func perform(_ fix: Check.Fix) {
        switch fix {
        case .openGrokBot:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: grokBundleID) {
                let cfg = NSWorkspace.OpenConfiguration()
                cfg.activates = false
                NSWorkspace.shared.openApplication(at: url, configuration: cfg)
            } else {
                Ops.shared.fail("grok", "未安装 Grok Bot")   // 原来点了没任何反应
            }
        case .restartServer:
            restartServer()
        case .accessibility:
            AX.requestTrust()
            openPrivacyPane("Privacy_Accessibility")
        case .microphone:
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                AVCaptureDevice.requestAccess(for: .audio) { _ in }
            } else {
                openPrivacyPane("Privacy_Microphone")
            }
        case .calendar:
            if CalendarService.status == .notDetermined {
                NSApp.activate()
                CalendarService.shared.requestAccess { _ in
                    Task { @MainActor in await AppModel.shared.refresh() }
                }
            } else {
                openPrivacyPane("Privacy_Calendars")
            }
        case .chooseMainBot:
            Onboarding.prepareGrok()
            NSApp.activate()
        case .none:
            break
        }
        Task {
            try? await Task.sleep(for: .seconds(2))
            await refresh()
        }
    }

    /// 按实际原因恢复。只在后台已启用且确实无响应时重启。
    func restartServer() {
        if case .permission = recovery { openLoginItemsSettings(); return }
        if recovery.isWaiting { return }
        let action = recovery
        Ops.shared.run("server", running: "正在检查…", done: "已连接") {
            await self.refresh()
            guard !self.serverReachable else { return }
            guard self.recovery == action else { throw OpFailure(msg: self.recovery.title) }
            guard !self.isInCall else { throw OpFailure(msg: "请在通话结束后重试。") }
            switch action {
            case .install: ServerHost.installIfNeeded { NSLog("服务器：\($0)") }
            case .loadLegacy: try ServerHost.startLegacy()
            case .manual, .register: try ServerHost.register()
            case .restart:
                let code = ServerHost.restart()
                guard code == 0 else { throw OpFailure(msg: "后台服务启动失败（\(code)）。") }
            default: throw OpFailure(msg: self.recovery.title)
            }
            self.serviceStart = Date()
            self.hasConnected = false
            for _ in 0..<Int(self.startupGrace + 20) {
                try await Task.sleep(for: .seconds(1))
                await self.refresh()
                if self.serverReachable { return }
                if case .permission = self.recovery { throw OpFailure(msg: "请允许后台活动。") }
                if let error = ServerHost.installError { throw OpFailure(msg: error) }
            }
            throw OpFailure(msg: "仍未连接。请查看日志 \(ServerHost.logPath)。")
        }
    }

    func copyDiagnostics() {
        let store = PanelStore.shared
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知"
        let summary = [
            "Jarvis \(version) · \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "后台 \(ServerHost.mode.rawValue) · \(serverReachable ? "已连接" : recovery.title)",
            "登录项 \(ServerHost.statusName(loginItemStatus))",
            "语音 \(serverReachable ? store.snap.provider : "未连接") · 已连接设备 \(store.devices.filter(\.reachable).count) 台",
            "未授权项目（含可选项） \(missingPermissions.isEmpty ? "无" : missingPermissions.joined(separator: "、"))",
            "局域网 \(Self.macSubnets().isEmpty ? "未检测到" : "有地址") · 待确认 \(store.snap.pending.count) 台 · 已允许 \(store.snap.trusted.count) 台",
            "设置 \(Onboarding.diagnostic)",
            "Codex \(Onboarding.codexBin == nil ? "未检测到" : "已安装")"
        ].joined(separator: "\n")
        Ops.shared.run("diagnostics", running: "正在拷贝…", done: "已拷贝") {
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.setString(summary, forType: .string) else { throw OpFailure(msg: "无法写入剪贴板") }
        }
    }

    // MARK: 按功能请求系统权限

    /// 还没开的系统权限（名字，按「系统设置」里的叫法）
    var missingPermissions: [String] {
        var m: [String] = []
        let grok = grokMode
        if grok && !AX.isTrusted { m.append("辅助功能") }
        if grok && AVCaptureDevice.authorizationStatus(for: .audio) != .authorized { m.append("麦克风") }
        if !calendarAllowed { m.append("日历") }
        if grok && AudioCapturePerm.status != 0 { m.append("系统录音") }
        return m
    }

    func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: 开机自启（SMAppService，用户可在设置和系统设置里关掉）

    var launchAtLogin: Bool {
        get { loginItemStatus == .enabled || loginItemStatus == .requiresApproval }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                UserDefaults.standard.set(!newValue, forKey: "loginItem.userOff")
                loginItemError = nil
            } catch {
                NSLog("无法设置登录时打开：\(error)")
                loginItemError = "系统不允许修改：\(error.localizedDescription)"
            }
            loginItemStatus = SMAppService.mainApp.status
        }
    }

    /// 用户 2026-11-29 明确要求开机自动启动：第一次打开时注册一次，之后以用户的选择为准（关掉就不再自动打开）
    private func firstLaunchLoginItem() {
        let key = "didRegisterLoginItemOnce"
        // App 换了位置（12-03 从 ~/Applications 挪到 /Applications）：原来登记的那份找不到了，开着的话在新位置重新登记
        if UserDefaults.standard.bool(forKey: key), SMAppService.mainApp.status == .notFound, !UserDefaults.standard.bool(forKey: "loginItem.userOff") {
            launchAtLogin = true
        }
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        if SMAppService.mainApp.status == .notRegistered {
            launchAtLogin = true
        }
    }

    func openLoginItemsSettings() { SMAppService.openSystemSettingsLoginItems() }
}
