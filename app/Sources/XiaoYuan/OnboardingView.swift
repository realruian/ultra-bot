// 第一次打开 Jarvis。基础通话走一条路径，选装功能单独申请权限。
import AppKit
import SwiftUI
import BridgeCore

struct OnboardingView: View {
    typealias Flow = Onboarding
    private var store: PanelStore { .shared }
    private var model: AppModel { .shared }
    private var step: Flow.Step { Flow.step }
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var pending: [DevicePermission] { store.snap.pending }
    private var devices: [Dev] { Flow.candidates }
    private var selected: Dev? {
        if store.obTarget != nil { return Flow.watch }
        return devices.count == 1 && pending.isEmpty ? devices.first : nil
    }

    var body: some View {
        GeometryReader { g in
            let small = g.size.height < Onb.compactBelow
            VStack(spacing: 0) {
                topBar.padding(.top, Space.pageTop).padding(.horizontal, Space.page)
                let page = bodyColumn(compact: small)
                    .frame(width: Onb.col)
                    .padding(.vertical, Space.l)
                ViewThatFits(in: .vertical) {
                    page.fixedSize(horizontal: false, vertical: true)
                    ScrollView { page.frame(maxWidth: .infinity) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .id(step)
                .transition(swapIn)
                footer.padding(.vertical, small ? Space.m : Space.xl)
            }
            .frame(width: g.size.width, height: g.size.height)
            .background(C.bg)
            .animation(reduce ? nil : Motion.swap, value: step)
        }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in Flow.tick() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            guard !store.obPreview else { return }
            Flow.tick()
            Flow.checkFirewall()
            if step == .extras { Monitor.shared.checkNotifyPermission() }
        }
    }

    private func bodyColumn(compact: Bool) -> some View {
        let large = step == .welcome || step == .done
        return VStack(spacing: compact ? Space.m : Space.l) {
            if (!compact || large) && !store.obHelp {
                hero(large && !compact ? Onb.face : Onb.faceMin).accessibilityHidden(true)
            }
            VStack(spacing: Space.s) {
                Text(head.0)
                    .font(.system(size: compact ? Onb.compactTitle : Onb.title, weight: .medium))
                    .tracking(-0.5).foregroundStyle(C.fg).accessibilityAddTraits(.isHeader)
                Text(head.1).font(.system(size: 13)).foregroundStyle(C.fg2)
                    .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.center)
            content
        }
    }

    private var topBar: some View {
        let steps = Flow.titled
        let index = steps.firstIndex(of: step.parent)
        let canBack = step != .welcome && step != .done
        return HStack {
            Button { Flow.back() } label: {
                Label("返回", systemImage: "chevron.left")
                    .frame(minHeight: Ctl.h).contentShape(Rectangle())
            }
            .buttonStyle(PressScale())
            .keyboardShortcut("[", modifiers: .command)
            .opacity(canBack ? 1 : 0).disabled(!canBack || store.obSwitching)
            .accessibilityHidden(!canBack)
            .frame(width: Onb.navigationWidth, alignment: .leading)
            Spacer()
            HStack(spacing: Space.m) {
                dots.accessibilityHidden(true)
                if let index {
                    Text("第 \(index + 1) 步，共 \(steps.count) 步").monospacedDigit()
                }
            }
            Spacer()
            Button(step.isGrok && store.obFromExtras ? "返回更多功能" : "稍后设置") {
                if step.isGrok && store.obFromExtras { Flow.go(.extras) } else { Flow.pause() }
            }
            .buttonStyle(.plain).frame(width: Onb.navigationWidth, height: Ctl.h, alignment: .trailing)
            .opacity(step == .done ? 0 : 1).disabled(step == .done || store.obSwitching)
            .accessibilityHidden(step == .done)
            .help("保留设置进度。可从总览或“设置”继续。")
        }
        .font(.system(size: 13)).foregroundStyle(C.fg2)
    }

    private var swapIn: AnyTransition {
        reduce ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 8)), removal: .opacity)
    }

    /// 进度点：做完的实心、现在这步拉长成胶囊、没到的浅灰（欢迎不亮、完成全亮）
    private var dots: some View {
        let steps = Onboarding.titled
        let cur = steps.firstIndex(of: step.parent) ?? (step == .done ? steps.count : -1)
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

    private var faceState: String {
        switch step {
        case .welcome: return "idle"
        case .mac: return Flow.macReady ? "happy" : "thinking"
        case .perms, .bot, .watch: return "curious"
        case .wifi: return "orbit"
        case .pair: return selected != nil ? "happy" : pending.isEmpty ? "orbit" : "curious"
        case .call: return Flow.trialOK ? "happy" : Flow.watch.map { Face.state(of: $0) } ?? "idle"
        case .extras, .done: return "happy"
        }
    }

    private var head: (String, String) {
        switch step {
        case .welcome: return ("欢迎使用 Jarvis", "先让 Mac 和 Ultra Bot 连上，再试一次语音对话。")
        case .mac: return ("准备这台 Mac", "如系统询问，请允许 Jarvis 访问本地网络。\n出现后台活动提示时，请允许 Jarvis 在后台运行。")
        case .watch: return ("设备屏幕上显示什么？", "给 Ultra Bot 接通电源，等屏幕亮起。Mac 保持连接原来的网络。")
        case .wifi: return ("用手机给设备配网", "准备好家里的 Wi-Fi 密码。只需在手机上操作。")
        case .pair:
            if !Flow.online { return ("Mac 暂时未连接", "先恢复后台服务，设备就可以重新连接。") }
            if selected != nil { return ("已连接到 Mac", "请确认下方是你要测试的设备。") }
            if !pending.isEmpty { return ("允许这台设备连接？", "只允许你刚开机的设备。允许后，它能使用语音和已开启的电脑操作。") }
            if !devices.isEmpty { return ("选择一台设备", "请选取这次要测试的设备。") }
            if store.obHelp { return ("检查设备连接", "检查以下三项。更改后给设备重新通电，再检查连接请求。") }
            return ("正在等待 Ultra Bot", "设备连上 Wi-Fi 后会自动来找这台 Mac。请保持设备通电。")
        case .call:
            if Flow.watch == nil { return ("设备暂时离线", "请检查设备电源和 Wi-Fi，再回到连接步骤。") }
            if Flow.trialOK { return ("听到设备的回答了吗？", "短按左键挂断。确认声音从设备播出后再继续。") }
            return ("试着和它说句话", "用设备试一次\(Flow.grok ? " Grok Bot " : " Seed ")通话。请对着设备说话。")
        case .extras: return ("设置更多功能", "以下功能可单独设置。以后按 ⌘, 也能回到这里。")
        case .done: return ("可以开始使用了", "下次保持这台 Mac 开机、联网并打开 Jarvis，设备会自动重连。")
        case .perms: return ("准备 Grok Bot", Flow.grok ? "按顺序检查应用、虚拟声卡和权限。" : "目前继续使用 Seed。确认主 bot 后再切换。")
        case .bot: return ("选择主 bot", "请在 Grok Bot 登录，选择接听设备来电的 bot。")
        }
    }

    @ViewBuilder private var content: some View {
        switch step {
        case .welcome:
            ObCard {
                ObLine("desktopcomputer", "Mac 和 Ultra Bot", "把设备放在手边，Mac 保持开盖并连接电源。")
                ObLine("wifi", "手机和 Wi-Fi 密码", "换过网络时，用手机帮设备连上 2.4 GHz Wi-Fi。")
                ObLine("waveform", "先配置语音服务", "按仓库 server 目录的说明启动服务。语音将发送至你配置的云端服务。")
            }
        case .mac:
            ObList(items: Flow.macItems)
            if !Flow.macReady { diagnostics }
        case .watch:
            ObCard {
                ObLine("qrcode", "显示“添加 Wi-Fi”二维码", "用手机加入设备的临时热点。", action: "去配网") { Flow.go(.wifi) }
                ObLine("eyes", "显示眼睛或已进入主页", "如果已经连上当前网络，可以直接找 Mac。", action: "找 Mac") { Flow.go(.pair) }
                ObLine("wifi.exclamationmark", "换了网络或 Wi-Fi 未连接", "主页下滑或长按右键，轻点“Wi-Fi”再点“添加”。", action: "去配网") { Flow.go(.wifi) }
                ObLine("questionmark.circle", "找不到 Mac 或 Mac 未响应", "核对网络、后台服务和连接请求。", action: "检查连接") {
                    Flow.go(.pair)
                    store.obHelp = pending.isEmpty && devices.isEmpty
                }
            }
        case .wifi:
            ObCard {
                ObLine("1.circle", "用手机相机扫设备上的二维码", "加入 Xiaozhi- 开头的热点。即使提示无互联网连接，也请保持连接。")
                ObLine("2.circle", "在手机上打开配网页", "没有自动弹出？在手机浏览器输入 http://192.168.4.1")
                ObLine("3.circle", "选家里的 2.4 GHz Wi-Fi，输入密码", "等设备退出配网页。Mac 可用同一路由器的 5 GHz 网络或网线。")
            }
        case .pair: pairing
        case .call: trial
        case .extras: SetupExtras()
        case .done:
            ObCard {
                ObLine("hand.tap", "接听和挂断", "短按左键开始通话，再按一次挂断。Ultra Bot Max 也可以说“Alexa”唤醒。")
                ObLine("slider.horizontal.3", "按自己的习惯调整", "在“对话设置”修改音色、称呼和记忆，或管理电脑操作和录音。")
                ObLine("questionmark.circle", "需要时再来设置", "按 ⌘, 打开设置，重新连接设备或拷贝诊断信息。")
            }
        case .perms:
            ObList(items: store.obGrokItems)
            if Flow.grok { seedButton }
        case .bot:
            if (store.botsLoaded && store.botAll.isEmpty) || !store.botRosterOk {
                ObCard {
                    ObLine("person.crop.circle", "还没有可用的 bot", "进入 Grok Bot，登录并确认至少有一个可通话的 bot。", action: "重新读取") {
                        Task { await store.loadBots() }
                    }
                }
            } else { BotStep() }
            if !Flow.grokReady { note("环境或权限有变化，请返回上一步检查。") }
            if model.isInCall { note("请先挂断当前通话，再切换模型。") }
            OpStatus(key: "provider")
        }
    }

    @ViewBuilder private var pairing: some View {
        if !Flow.online {
            ObList(items: Flow.macItems)
            diagnostics
        } else {
            if !pending.isEmpty {
                DeviceRequests(setup: true)
                if pending.count > 1 { note("有多台设备发来请求。无法确认时，先关闭其他设备，等待旧请求过期，再给要连接的设备通电。") }
            }
            if !devices.isEmpty {
                ObCard {
                    ForEach(devices) { device in
                        if selected?.id == device.id {
                            ObLine("checkmark.circle", device.name, "设备编号 \(device.id.uppercased())")
                        } else {
                            ObLine("waveform", device.name, "设备编号 \(device.id.uppercased())", action: "试通话") {
                                Flow.test(device)
                            }
                        }
                    }
                }
            } else if pending.isEmpty && !store.obHelp {
                let approved = !store.snap.trusted.isEmpty
                ObCard {
                    ObLine(approved ? "checkmark.shield" : "wifi", approved ? "已允许，正在等待设备重连" : "等待新的连接请求",
                           approved ? "如果还停在“找不到 Mac”，请给设备重新通电。" : "开启接入确认后，请在这里允许设备连接。Mac 请保持连接原来的网络。")
                }
                OpStatus(key: "deviceAccess")
            }
            if selected == nil && pending.isEmpty {
                if store.obHelp {
                    ObCard {
                        ObLine("network", "确认在同一个私人网络", "避开访客网络和设备隔离。若另一台 Mac 也在运行 Jarvis，请将旧 Mac 关机。")
                        ObLine("lock.shield", "检查本地网络", "在“隐私与安全性 → 本地网络”中检查 Jarvis 或它的后台服务。", action: "前往设置") {
                            model.openPrivacyPane("Privacy_LocalNetwork")
                        }
                        ObCheck(item: Flow.firewallItem)
                    }
                    diagnostics
                } else {
                    Button("重新设置 Wi-Fi") { Flow.go(.wifi) }
                        .buttonStyle(.plain).foregroundStyle(C.fg2)
                }
            }
        }
    }

    @ViewBuilder private var trial: some View {
        if let device = Flow.watch {
            let bot = device.name.lowercased().contains("max") || device.name.lowercased().contains("super") || device.info["model"]?.lowercased().contains("superbot") == true
            ObCard {
                ObLine("hand.tap", "短按设备左键", bot ? "也可以说“Alexa”。不用长按。" : "听到接通提示后开始说话。")
                ObLine("mic", "问一句“现在几点了？”", trialStatus)
                ObLine("speaker.wave.2", "听完后短按左键挂断", "如果没听清，可以再问一次。")
            }
            if store.obHelp {
                note("确认音量没有调到最低，Mac 能访问互联网。\(Flow.grok ? "确认 Grok Bot 已登录、麦克风选中 BlackHole 2ch，系统录音已允许。" : "如果一直没有回答，请核对语音服务的密钥和额度。")")
                HStack {
                    PillButton(title: "重新测试", disabled: model.isInCall) { Flow.go(.call) }
                    if Flow.grok { seedButton }
                    PillButton(title: "检查连接") { Flow.go(.pair) }
                }
                diagnostics
            } else {
                Button("没有接通或听不到回复") { store.obHelp = true }.buttonStyle(.plain).foregroundStyle(C.fg2)
            }
        } else { diagnostics }
    }

    private var trialStatus: String {
        if Flow.grok {
            if let error = store.obCallError { return error }
            if store.obMicOk == false { return "Grok Bot 正在用其他麦克风，请改用 BlackHole 2ch。" }
            if Flow.trialOK { return "通话已接通，虚拟麦克风已连接。请确认实际听到了回答。" }
            return store.obSawCall ? "正在检查 Grok Bot 的麦克风…" : "等待 Grok Bot 接通…"
        }
        switch store.obTrial {
        case .ready: return "正在等待这台设备传来你的声音。"
        case .heard: return "已收到你的问题，正在等回复。"
        case .replied: return "Mac 已收到回复，请确认设备也播出了回答。"
        }
    }

    private var diagnostics: some View {
        HStack(spacing: Space.m) {
            Button("拷贝诊断信息") { model.copyDiagnostics() }.buttonStyle(.plain).foregroundStyle(C.fg2)
            OpStatus(key: "diagnostics")
        }.font(.system(size: 12))
    }
    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(C.fg2)
            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
    }

    private var seedButton: some View {
        HStack {
            PillButton(title: "改用 Seed", disabled: model.isInCall || Ops.shared.busy("provider")) { store.setProvider("seed") }
            OpStatus(key: "provider")
        }
    }

    @ViewBuilder private var footer: some View {
        switch step {
        case .welcome: primary("开始设置") { Flow.go(.mac) }
        case .mac:
            if Flow.macReady { primary("连接 Ultra Bot") { Flow.go(.watch) } }
            else {
                primary("重新检查") {
                    Flow.checkFirewall()
                    Flow.tick()
                    Task { await model.refresh() }
                }
            }
        case .watch:
            if !pending.isEmpty || !devices.isEmpty {
                primary(!pending.isEmpty ? "查看连接请求" : "查看已连接设备") { Flow.go(.pair) }
            }
        case .wifi: primary(pending.isEmpty ? "已连上 Wi-Fi，下一步" : "查看连接请求") { Flow.go(.pair) }
        case .pair:
            if !Flow.online { primary("检查 Mac") { Flow.go(.mac) } }
            else if let selected { primary("开始试通话") { Flow.test(selected) } }
            else if pending.isEmpty && devices.isEmpty {
                primary(store.obHelp ? "重新检查连接" : "检查连接") {
                    if store.obHelp { store.reload() }
                    store.obHelp.toggle()
                    Flow.checkFirewall()
                }
            }
        case .call:
            if Flow.watch == nil { primary("重新连接") { Flow.go(.pair) } }
            else {
                let ready = Flow.trialOK && !model.isInCall
                primary(Flow.trialOK && model.isInCall ? "请先挂断" : "我听到回复了", ready) {
                    if Flow.trialOK && Flow.watch != nil && !model.isInCall { Flow.go(.extras) }
                }
            }
        case .extras: primary("完成设置") { Flow.go(.done) }
        case .done: primary("开始使用 Jarvis") { Flow.finish() }
        case .perms:
            if !Flow.online { primary("检查 Mac") { Flow.go(.mac) } }
            else { primary("选择主 bot", Flow.grokReady) { Flow.go(.bot) } }
        case .bot:
            primary(Flow.grok ? "测试 Grok Bot" : "切换并测试 Grok Bot",
                    Flow.online && Flow.grokReady && store.botMainFound && store.botRosterOk && !store.botAll.isEmpty &&
                    !store.botMainSaving && store.botMainError == nil && !model.isInCall && !store.obSwitching) { Flow.switchGrok() }
        }
    }

    private func primary(_ title: String, _ enabled: Bool = true, _ action: @escaping () -> Void) -> some View {
        PillButton(title: title, kind: .primary, height: Onb.cta, hPad: Onb.ctaPad, disabled: !enabled, action: action)
            .keyboardShortcut(.defaultAction)
    }
}

private struct ObLine: View {
    let icon: String
    let title: String
    let detail: String
    var button: String?
    var perform: () -> Void
    init(_ icon: String, _ title: String, _ detail: String, action: String? = nil, perform: @escaping () -> Void = {}) {
        self.icon = icon; self.title = title; self.detail = detail; button = action; self.perform = perform
    }
    var body: some View {
        ObRow(icon: icon, title: title, detail: detail) {
            if let button { PillButton(title: button, action: perform).accessibilityLabel("\(title)，\(button)") }
        }
    }
}

private struct ObRow<Trailing: View>: View {
    let icon: String
    let title: String
    let detail: String
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: Space.m) {
            ObTile(symbol: icon).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(C.fg)
                if !detail.isEmpty {
                    Text(detail).font(.system(size: 12)).foregroundStyle(C.fg2).lineSpacing(2).textSelection(.enabled)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            trailing.fixedSize()
        }
        .padding(.vertical, Space.m).padding(.horizontal, Space.l)
        .frame(minHeight: Onb.row)
    }
}

private struct ObCheck: View {
    let item: ObItem
    var body: some View {
        let error = item.op.flatMap { Ops.shared.failure($0) }
        ObRow(icon: item.icon, title: item.title, detail: item.ok ? item.why : error ?? item.why) {
            if item.ok {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 17)).foregroundStyle(C.ok).accessibilityLabel("已就绪")
            } else if item.waiting || (item.op.map { Ops.shared.busy($0) } ?? false) {
                ProgressView().controlSize(.small)
            } else if let fix = item.fix {
                PillButton(title: fix.0, action: fix.1).accessibilityLabel("\(item.title)，\(fix.0)")
            } else {
                Image(systemName: "exclamationmark.circle").foregroundStyle(C.warn).accessibilityLabel("需检查")
            }
        }
    }
}
private struct ObList: View {
    let items: [ObItem]
    var body: some View {
        ObCard {
            ForEach(Array(items.enumerated()), id: \.offset) { _, item in ObCheck(item: item) }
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
                    if AppModel.shared.serverReachable {
                        PillButton(title: "重新读取") { Task { await store.loadBots() } }
                    } else if let label = AppModel.shared.recovery.action {
                        PillButton(title: label) { AppModel.shared.perform(.restartServer) }
                    }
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


struct SetupExtras: View {
    var openGrok: () -> Void = { Onboarding.prepareGrok() }
    var showNotify = true
    private var mon: Monitor { .shared }
    private var model: AppModel { .shared }
    private var store: PanelStore { .shared }

    var body: some View {
        VStack(spacing: Space.s) {
            ObCard {
                ObRow(icon: "calendar", title: "日历", detail: model.calendarAllowed ? "已允许。可以问“今天有什么安排？”" : "允许读取日历后，可以用语音查看日程。") {
                    if model.calendarAllowed {
                        PillButton(title: "管理") { model.openPrivacyPane("Privacy_Calendars") }
                    } else {
                        PillButton(title: CalendarService.status == .notDetermined ? "允许读取" : "前往设置") { model.perform(.calendar) }
                    }
                }
                if showNotify {
                    ObRow(icon: "bell", title: "问题通知", detail: mon.notifyDenied ? "系统通知已关闭。" : "设备或服务遇到问题时提醒你。") {
                        if mon.notifyDenied {
                            PillButton(title: "前往设置") { mon.openNotificationSettings() }
                        }
                        BlackSwitch(isOn: mon.notify, label: "问题通知") { mon.notify = $0 }
                    }
                }
                ObRow(icon: "desktopcomputer", title: "允许语音操作电脑", detail: "可操作这台 Mac 和发起任务。仅在可信环境开启。") {
                    BlackSwitch(isOn: store.snap.controlEnabled, label: "允许语音操作电脑") { store.toggleOption("toggle_codex", on: $0) }
                        .disabled(!Onboarding.online || Ops.shared.busy("toggle_codex"))
                }
                if store.snap.controlEnabled { ObCheck(item: Onboarding.codexItem) }
                ObLine("phone", "Grok Bot 通话", model.grokMode ? "已选用。可重新检查声卡和权限。" : "需要在本机登录 Grok Bot 并安装虚拟声卡。", action: "设置", perform: openGrok)
            }
            OpStatus(key: "toggle_codex")
        }
    }
}
