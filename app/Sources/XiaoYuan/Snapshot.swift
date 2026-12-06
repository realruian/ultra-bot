// 调试命令 snapshot：不开窗口，等服务器数据到了，把「侧栏 + 某一页」按窗口默认大小 1180×800 渲染成 PNG（@2x）。
import AppKit
import SwiftUI

@MainActor
enum SnapshotCmd {
    @ViewBuilder static func pageView(_ p: String) -> some View {
        switch p {
        case "events": EventsPage()
        case "chats": ChatsPage()
        case "logs": LogsPage()
        case "settings": SettingsPage()
        case "device": DevicePage()
        case "prefs": SettingsView()
        default: OverviewPage()
        }
    }

    static func run(out: String, page: String, theme: String = "light", width: CGFloat = 1180) {
        _ = NSApplication.shared
        let store = PanelStore.shared
        // 页面可以写成 device@<设备 id>，看某一台的设备页；<页>@down：不连服务器，看「服务器未运行」时的样子
        let parts = page.split(separator: "@", maxSplits: 1).map(String.init)
        if parts.count > 1 && parts[1] == "down" { store.serverOk = false } else { store.start() }
        let page = parts[0]
        if parts.count > 1 && ["seed", "grokcall"].contains(parts[1]) { store.snapshotProvider = parts[1] }
        else if parts.count > 1 && parts[1].hasPrefix("dialog-") { store.dialog = String(parts[1].dropFirst(7)) }   // settings@dialog-persona：画弹窗
        else if parts.count > 1 && parts[1] == "bad" { store.eventFilter = "bad" }   // events@bad：只看问题（事件少，整页画得下）
        else if parts.count > 1 && parts[1] != "down" { store.previewDevice(parts[1]) }
        if let p = Page(rawValue: page) { store.page = p }
        if store.page == .settings { Task { await store.loadBots() } }
        if store.page == .chats { Task { await store.loadChats() } }
        store.pickerShown = false
        store.introShown = true
        store.overviewWidth = min(1240, width - 240) - 64   // 离屏渲染时 onGeometryChange 来不及触发，先按窗口宽算好
        RunLoop.main.run(until: Date().addingTimeInterval(5))   // 等状态推过来
        if page == "onboarding" {   // onboarding@<第几步 0-6>：真的走进那一步，等它的动画跑一会再画
            Onboarding.start()
            RunLoop.main.run(until: Date().addingTimeInterval(2))
            if parts.count > 1, let n = Int(parts[1].prefix(1)), let st = Onboarding.Step(rawValue: n) { Onboarding.go(st) }
            RunLoop.main.run(until: Date().addingTimeInterval(4))
            if parts.count > 1, parts[1].hasSuffix("x") {   // onboarding@4x / @5x：看异常画面（等手表超时、没接通）
                store.obWatchSlow = true
                store.obCallError = "Grok Bot 未打开"
            }
            render(OnboardingView().frame(width: width, height: 760), out: out, theme: theme)
        }
        let view = HStack(spacing: 0) {
            Sidebar().frame(width: 240)
            Group { if ["device", "settings", "events", "logs"].contains(page) { pageView(page).pageFrame(scroll: false, maxWidth: 1240) } else if page == "overview" { pageView(page).pageFrame(scroll: false, maxWidth: 1240).overlay(alignment: .top) { OverviewTopBar.pinned } } else { pageView(page).pageFrame(scroll: false) } }.frame(maxWidth: .infinity, maxHeight: .infinity).background(C.bg).overlay { if store.dialog != nil { ConvDialog() } }   // ImageRenderer 画不出 ScrollView，直接画页面
        }
        .frame(width: width, height: width < 1000 ? 1500 : 1000)
        render(view, out: out, theme: theme)
    }

    static func render(_ content: some View, out: String, theme: String) -> Never {
        let view = content.environment(\.colorScheme, theme == "dark" ? .dark : .light)
        let ap = NSAppearance(named: theme == "dark" ? .darkAqua : .aqua)!
        NSApp.appearance = ap
        let r = ImageRenderer(content: view)
        r.scale = 2
        var image: NSImage?
        ap.performAsCurrentDrawingAppearance { image = r.nsImage }
        guard let img = image, let tiff = img.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { fail("渲染失败") }
        do { try png.write(to: URL(fileURLWithPath: out)); print("已存：\(out)") } catch { fail("写不进 \(out)：\(error)") }
        exit(0)
    }
}
