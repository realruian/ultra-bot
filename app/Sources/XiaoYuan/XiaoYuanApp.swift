// 「Jarvis」桌面 App 的入口：主窗口（原生后台）、顶部状态图标、设置。

import AppKit
import SwiftUI

struct XiaoYuanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true

    var body: some Scene {
        Window("Jarvis", id: "main") {
            MainView()
                .frame(minWidth: 900, minHeight: 600)
        }
        .windowStyle(.hiddenTitleBar)          // 内容铺到顶；再由 WindowChrome 装上系统透明工具栏（红黄绿位置、双击、拖动交给系统）
        .windowToolbarStyle(.unified(showsTitle: false))
        .defaultSize(width: 1180, height: 800)
        .commands {
            CommandGroup(replacing: .appSettings) { OpenSettingsButton().keyboardShortcut(",") }
            CommandGroup(replacing: .help) { OpenSetupGuide() }
            CommandGroup(after: .toolbar) {
                Button("重新连接服务器") { NotificationCenter.default.post(name: .reloadPanel, object: nil) }
                    .keyboardShortcut("r")
            }
        }

        Window("Jarvis 上手指南", id: "guide") {
            SetupGuide()
        }
        .defaultSize(width: 660, height: 720)
        .restorationBehavior(.disabled)

        // 软件设置：和主窗口同款（无标题栏、内容铺满、同一套颜色），居中打开、只能这么大
        Window("设置", id: "settings") {
            SettingsView()
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)
        .restorationBehavior(.disabled)

        // 顶部状态图标。按 HIG：可以在设置里关掉，App 不依赖它（程序坞里的图标和窗口照样能用）

        MenuBarExtra(isInserted: $showMenuBarExtra) {
            MenuContent()
        } label: {
            Image(nsImage: StatusIcon.image(AppModel.shared.statusIcon))
                .accessibilityLabel("Jarvis：\(AppModel.shared.statusText)")
        }
    }
}

extension Notification.Name {
    static let reloadPanel = Notification.Name("XiaoYuanReloadPanel")
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // 设置里关了「在程序坞显示」：一启动就不进程序坞（菜单栏图标一定开着，见 SettingsView）
        if !DockIcon.isOn { NSApp.setActivationPolicy(.accessory) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { @MainActor in AppModel.shared.start() }
        // 开机自动启动时不弹窗口，只在后台接线；自己双击打开时照常显示窗口
        if Self.launchedAsLoginItem {
            DispatchQueue.main.async {
                for w in NSApp.windows where w.identifier?.rawValue.hasPrefix("main") == true { w.close() }
            }
        }
    }

    /// 关掉窗口后 App 继续在后台接线
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private static var launchedAsLoginItem: Bool {
        guard let ev = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return ev.eventID == kAEOpenApplication
            && ev.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}

/// 「设置…」：打开（或拿到前面）软件设置窗口
struct OpenSettingsButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("设置…") { openWindow(id: "settings"); NSApp.activate() }
    }
}

/// 程序坞图标开关：开 = 普通 App；关 = 只在菜单栏（.accessory，窗口照常能开）
enum DockIcon {
    static let key = "showDockIcon"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    @MainActor static func apply(_ on: Bool) {
        NSApp.setActivationPolicy(on ? .regular : .accessory)
        // 切到 .accessory 时系统会把 App 推到后面，设置窗口跟着不见：拉回前面
        DispatchQueue.main.async {
            NSApp.activate()
            NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("settings") == true }?.makeKeyAndOrderFront(nil)
        }
    }
}
