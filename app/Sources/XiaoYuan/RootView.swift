// 主窗口：左边侧栏（贴边全高、不悬浮），右边当前页；左下角设备切换；打开时先「选择设备」。
// 样子照原来定稿的网页后台 1:1（DESIGN.md）。

import AppKit
import SwiftUI

struct RootView: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                Sidebar().frame(width: 240)
                PageHost()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(C.bg)
            }
            .accessibilityHidden(store.pickerShown || store.dialog != nil)
            if store.menuOpen {
                // 点菜单外面任何地方关掉菜单
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { store.menuOpen = false }
                DevMenu()
                    .frame(width: 220)
                    .transition(reduce ? .opacity : .asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)).combined(with: .offset(y: 4)),
                        removal: .opacity))
                    .padding(.leading, 10)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 10 + 44 + 4)
            }
            if store.pickerShown {
                DevicePicker().contentShape(Rectangle()).transition(.opacity)
            }
            // 对话设置的弹窗（名称、人设、bot 名单…）
            if store.dialog != nil {
                ConvDialog().transition(reduce ? .opacity : .opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(Motion.popover, value: store.dialog)
        .animation(Motion.popover, value: store.menuOpen)
        .animation(Motion.out(0.2), value: store.pickerShown)
        .onExitCommand {
            if store.menuOpen { store.menuOpen = false }
            else if store.pickerShown { store.pickerShown = false }
            else if let k = store.dialog { store.closeDialog(k) }
        }
        // 焦点被清掉（makeFirstResponder(nil)）时 onExitCommand 收不到 Esc：菜单 / 选择设备开着时用键盘快捷键兜底
        .background {
            if store.menuOpen || store.pickerShown || store.dialog != nil {
                Button("") {
                    if store.menuOpen { store.menuOpen = false }
                    else if store.pickerShown { store.pickerShown = false }
                    else if let k = store.dialog { store.closeDialog(k) }
                }
                .keyboardShortcut(.cancelAction).hidden()
            }
        }
        .onDisappear { store.windowClosed() }
        .onAppear {
            store.start()
            store.pageChanged()   // 窗口关了又打开：日志页的自动刷新接着跑
            ClickAwayToBlur.install()   // 点搜索框以外的地方就退出搜索
            TitlebarDoubleClick.install()   // 双击顶部缩放（macOS 27 工具栏会吞掉双击）
            // 打开时别让侧栏搜索框自动抢焦点（不然一打字就把侧栏筛空了）
            DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .onChange(of: store.pickerShown) { _, _ in
            DispatchQueue.main.async { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
    }
}

// MARK: 侧栏

private struct NavEntry { let page: Page; let title: String; let icon: String }

private let navGroups: [(String?, [NavEntry])] = [
    (nil, [NavEntry(page: .overview, title: "总览", icon: "overview")]),
    ("记录", [NavEntry(page: .chats, title: "对话记录", icon: "chats"),
              NavEntry(page: .events, title: "事件", icon: "events"),
              NavEntry(page: .logs, title: "日志", icon: "logs")]),
    ("配置", [NavEntry(page: .settings, title: "对话设置", icon: "settings"),
              NavEntry(page: .device, title: "设备", icon: "device")]),
]

struct Sidebar: View {
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Jarvis")
                .font(Wordmark.font(size: 26))
                .kerning(-0.52)                                 // 字距收 0.02em
                .foregroundStyle(C.fg)
                .frame(height: 30, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            SearchField()
                .padding(.bottom, 4)
            let q = store.search.trimmingCharacters(in: .whitespaces)
            VStack(alignment: .leading, spacing: 2) {      // 网页 .nav 的 gap 2
                ForEach(Array(navGroups.enumerated()), id: \.offset) { _, g in
                    let items = g.1.filter { q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) }
                    if let sec = g.0, q.isEmpty {
                        Text(sec).font(.system(size: 11)).foregroundStyle(C.fg3)
                            .frame(height: 15.75)
                            .padding(.horizontal, 12).padding(.top, 16).padding(.bottom, 4)
                    }
                    ForEach(items, id: \.title) { NavRow(entry: $0) }
                }
            }
            Spacer(minLength: 0)
            DevSwitch()
        }
        .padding(.top, Space.pageTop)   // 工具栏下面开始（红黄绿在上面那一行）
        .padding(.horizontal, 10)
        .padding(.bottom, 10)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(C.side)
        .overlay(alignment: .trailing) { Rectangle().fill(C.sideLine).frame(width: 1) }
    }
}

private struct SearchField: View {
    @FocusState private var focused: Bool
    private var store: PanelStore { PanelStore.shared }
    var body: some View {
        HStack(spacing: 6) {
            Icons.image("search").resizable().frame(width: 16, height: 16).foregroundStyle(C.fg3)
            TextField("搜索", text: Binding(get: { store.search }, set: { store.search = $0 }))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
                .onSubmit {
                    let q = store.search.trimmingCharacters(in: .whitespaces)
                    if let first = navGroups.flatMap(\.1).first(where: { q.isEmpty || $0.title.localizedCaseInsensitiveContains(q) }) { go(first.page) }
                    store.search = ""; focused = false   // 跳过去了就清掉筛选（原来侧栏只剩一行，还得再按 Esc）
                }
                .onExitCommand { store.search = ""; focused = false }   // Esc：清空并退出搜索
            // ⌘F 聚焦搜索（Mac 标准）
            Button("") { focused = true }.keyboardShortcut("f").hidden().frame(width: 0, height: 0)
        }
        // 窗口每次变成当前窗口：搜索框是空的就不要占着焦点（macOS 会把焦点交给第一个输入框）
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            if store.search.isEmpty { DispatchQueue.main.async { focused = false; NSApp.keyWindow?.makeFirstResponder(nil) } }
        }
        .padding(.leading, 13).padding(.trailing, 14)
        .frame(height: 32)
        .background(Capsule().fill(C.field))
        .overlay(Capsule().strokeBorder(C.fieldEdge, lineWidth: 1))
    }
}

@MainActor func go(_ p: Page) {
    let s = PanelStore.shared
    s.page = p
    s.menuOpen = false
    s.pageChanged()
}

private struct NavRow: View {
    let entry: NavEntry
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        let on = store.page == entry.page
        let hovered = store.hover == "nav-\(entry.icon)"
        Button { go(entry.page) } label: { HStack(spacing: 12) {
            Icons.image("\(entry.icon)-\(on ? "on" : "off")")
                .resizable().frame(width: 18, height: 18)
                .foregroundStyle(C.fg)
            Text(entry.title).font(.system(size: 13)).foregroundStyle(C.fg)
            Spacer(minLength: 0)
            // 对话设置有没保存的改动（bot 名单 / Seed 助手）：侧栏这一行挂个小点，切走了也看得见
            if entry.page == .settings && (store.botsDirty || store.personaDirty) { Dot(color: C.fg2).accessibilityLabel("未保存") }
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .fill(on ? C.navOn : hovered ? C.hover : .clear))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(on ? C.cardEdge : .clear, lineWidth: 1))
        .contentShape(Rectangle()) }
        .buttonStyle(RowPress(radius: Radius.card))
        .animation(Motion.hover, value: hovered)
        .onHover { store.hover = $0 ? "nav-\(entry.icon)" : (store.hover == "nav-\(entry.icon)" ? nil : store.hover) }
        .accessibilityLabel(entry.title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: 左下角设备切换

/// 第二行状态：出问题（红）> 通话中 > 设备自己的状态（绿点在线、灰点离线）
@MainActor func footStatus() -> (String, Color, Bool) {
    let s = PanelStore.shared, app = AppModel.shared
    if s.serverOk == false { return ("服务器未运行", C.danger, true) }
    // 别的设备不在同一网络，不写在这台下面（12-06：选着 superbot 却显示「StopWatch 与 Mac 不在同一网络」）
    let mine = app.problems.first { !$0.id.hasPrefix("net-") || $0.title.contains(s.curDev?.name ?? "\u{0}") }
    if let p = mine { return (p.title, C.danger, true) }
    if s.serverOk == nil { return ("正在连接…", C.fg3, false) }
    let d = s.curDev
    if let d, d.online, app.isInCall { return ("通话中", C.online, false) }
    return (s.devStatus(d), (d?.reachable ?? false) ? C.online : C.fg3, false)
}

private struct DevSwitch: View {
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        let d = store.curDev
        let (text, dot, bad) = footStatus()
        let hot = store.menuOpen || store.hover == "devcur"
        VStack(spacing: 0) {
            Rectangle().fill(C.sideLine).frame(height: 1).padding(.horizontal, -10)
            Button { store.menuOpen.toggle() } label: { HStack(spacing: 10) {
                DevAvatar(kind: d?.kind ?? "round", online: d?.reachable ?? false, size: 28)
                VStack(alignment: .leading, spacing: 0) {
                    Text(d?.name ?? "Jarvis").font(.system(size: 13)).foregroundStyle(C.fg)
                        .lineLimit(1)
                    HStack(spacing: 5) {
                        Dot(color: dot)
                        Text(text).font(.system(size: 11)).foregroundStyle(bad ? C.danger : C.fg2).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium)).foregroundStyle(C.fg3)
            }
            .padding(.horizontal, 12)
            .frame(height: 44)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(hot ? C.hover : .clear))
            .contentShape(Rectangle()) }
            .buttonStyle(RowPress(radius: Radius.card))
            .animation(Motion.hover, value: hot)
            .onHover { store.hover = $0 ? "devcur" : (store.hover == "devcur" ? nil : store.hover) }
            .accessibilityLabel("\(d?.name ?? "Jarvis")，\(text)")
            .accessibilityHint("切换设备")
            .padding(.top, 6)
        }
    }
}

/// 点开的菜单：像 macOS 菜单，13pt、圆角 10
private struct DevMenu: View {
    @Environment(\.openWindow) private var openWindow
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("切换设备").font(.system(size: 11)).foregroundStyle(C.fg3).padding(.horizontal, 8).padding(.vertical, 4)
            ForEach(store.devices) { d in
                item(id: "m-\(d.id)", action: { store.selectDevice(d.id) }) {
                    HStack(spacing: 8) {
                        DevAvatar(kind: d.kind, online: d.reachable, size: 22)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(d.name).font(.system(size: 13)).foregroundStyle(C.fg)
                            Text(store.devStatus(d)).font(.system(size: 11)).foregroundStyle(C.fg2)
                        }
                        Spacer(minLength: 8)
                        if d.id == store.curDev?.id { Text("✓").font(.system(size: 12)).foregroundStyle(C.fg) }
                    }
                    .frame(minHeight: 36)
                }
            }
            Rectangle().fill(C.line).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 4)
            item(id: "m-pick", action: { store.openPicker() }) {
                Text("选择设备…").font(.system(size: 13)).foregroundStyle(C.fg).frame(height: 24)
            }
            Rectangle().fill(C.line).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 4)
            item(id: "m-settings", action: { store.menuOpen = false; openWindow(id: "settings"); NSApp.activate() }) {
                HStack {
                    Text("设置…").font(.system(size: 13)).foregroundStyle(C.fg)
                    Spacer()
                    Text("⌘,").font(.system(size: 12)).foregroundStyle(C.fg3)
                }
                .frame(height: 24)
            }
        }
        .padding(6)
        .floating()
    }

    private func item<V: View>(id: String, action: @escaping () -> Void, @ViewBuilder _ v: () -> V) -> some View {
        Button(action: action) {
            v()
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Radius.item, style: .continuous).fill(store.hover == id ? C.hover : .clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(RowPress(radius: Radius.item))
        .animation(Motion.hover, value: store.hover == id)
        .onHover { store.hover = $0 ? id : (store.hover == id ? nil : store.hover) }
    }
}

// MARK: 选择设备（引导页）

struct DevicePicker: View {
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        VStack(spacing: 0) {
            Text("选择设备").font(.system(size: 22, weight: .medium)).foregroundStyle(C.fg)
            // 服务器连上了但一台设备都没有：说明一句，「打开」照样能点（原来这时按钮点不了、Esc 也关不掉）
            // 列表空着时说清楚在等什么（原来连接中 / 服务器断开时是一块空白加一个灰按钮）；「打开」照样能点
            let none = store.devices.isEmpty
            if none {
                Text(store.serverOk == nil ? "正在连接…" : store.serverOk == false ? "服务器未运行"
                     : "无设备").font(.system(size: 12)).foregroundStyle(C.fg2)
                    .padding(.top, 44)
            } else {
                HStack(alignment: .top, spacing: 40) {
                    ForEach(store.devices) { d in card(d) }
                }
                .padding(.top, 44)
            }
            PickerGo(enabled: store.pickId != nil || none) {
                if let id = store.pickId { store.selectDevice(id) } else { store.pickerShown = false }
            }
                .padding(.top, 44)
            Toggle("启动时显示此页面", isOn: Binding(get: { store.showPickerOnLaunch }, set: { store.showPickerOnLaunch = $0 }))
                .toggleStyle(.checkbox)
                .font(.system(size: 13))
                .foregroundStyle(C.fg2)
                .padding(.top, 14)
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(C.bg)
    }

    private func card(_ d: Dev) -> some View {
        let on = store.pickId == d.id
        let hot = on || store.hover == "pk-\(d.id)"
        return Button { store.pickId = d.id } label: {
            VStack(spacing: 14) {
                Bubble(text: "\(d.name) · \(store.devStatus(d))", on: on)
                DevAvatar(kind: d.kind, online: d.reachable, size: 96)
            }
            .frame(minWidth: 160)
            .opacity(hot ? 1 : 0.5)
            .animation(Motion.hover, value: hot)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressScale())
        .simultaneousGesture(TapGesture(count: 2).onEnded { store.selectDevice(d.id) })
        .accessibilityLabel("\(d.name)，\(store.devStatus(d))")
        .accessibilityAddTraits(on ? .isSelected : [])
        .onHover { store.hover = $0 ? "pk-\(d.id)" : (store.hover == "pk-\(d.id)" ? nil : store.hover) }
    }
}

/// 设备头顶的气泡：选中黑底白字
private struct Bubble: View {
    let text: String
    let on: Bool
    var body: some View {
        VStack(spacing: 0) {
            Text(text).font(.system(size: 12)).foregroundStyle(on ? C.ink : C.fg2)
                .padding(.horizontal, 11).padding(.vertical, 5)
                .background(Capsule().fill(on ? C.fg : C.fill))
            Triangle().fill(on ? C.fg : C.fill).frame(width: 10, height: 5)
        }
        .padding(.bottom, -5)
    }
}

private struct Triangle: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.closeSubpath(); return p
    }
}

/// 「进入」：extraLarge 档（13pt、高 36），定宽 200
private struct PickerGo: View {
    let enabled: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Text("打开").font(.system(size: 13)).foregroundStyle(C.ink)
                .frame(width: 200, height: 36)
                .background(Capsule().fill(C.fg))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .opacity(enabled ? 1 : 0.35)
        .disabled(!enabled)
        .keyboardShortcut(.defaultAction)
    }
}

