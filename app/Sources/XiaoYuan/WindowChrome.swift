// 窗口外框（macOS 27）：用系统的统一工具栏（空的、透明、不显示标题），内容铺到顶。
// 这样红黄绿的位置、居中、Liquid Glass 外观、双击顶部（跟随系统设置：缩放 / 填充 / 最小化）、拖动、全屏都交给系统。
// 之前只隐藏标题栏，系统按“只有标题栏”的窗口把按钮放在离角 9pt，双击顶部也被我们的内容吃掉。规则见 DESIGN.md「窗口」。

import AppKit
import SwiftUI

enum WindowChrome {
    /// 工具栏那一行的高度（本机 macOS 27 实测，见 configure 里写的日志）；页面内容从这下面开始
    static var toolbarHeight: CGFloat = 52

    static func configure(_ w: NSWindow) {
        if w.toolbar == nil {
            let t = NSToolbar(identifier: "jarvis.\(w.identifier?.rawValue ?? "window")")
            t.showsBaselineSeparator = false
            t.allowsUserCustomization = false
            w.toolbar = t
        }
        w.toolbarStyle = .unified
        w.titleVisibility = .hidden
        w.titlebarAppearsTransparent = true
        w.styleMask.insert(.fullSizeContentView)
        w.titlebarSeparatorStyle = .none
        w.layoutIfNeeded()
        // 量一下真实位置，写日志（DESIGN.md 里的数值来自这里）
        if let b = w.standardWindowButton(.closeButton) {
            let f = b.convert(b.bounds, to: nil)
            let top = w.frame.height - f.maxY
            let bar = w.frame.height - w.contentLayoutRect.maxY
            toolbarHeight = bar
            let line = String(format: "%@ %@ 关闭按钮 左 %.1f 上 %.1f；工具栏高 %.1f\n",
                              Date().description, w.identifier?.rawValue ?? "?", f.minX, top, bar)
            let url = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/jarvis-window.log")
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
            else { try? line.write(to: url, atomically: true, encoding: .utf8) }
        }
    }
}

/// 放进视图里，拿到所在窗口后配置外框
struct WindowChromeHook: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async { if let w = v.window { WindowChrome.configure(w) } }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {
        if let w = v.window, w.toolbar == nil { WindowChrome.configure(w) }
    }
}

/// 顶部那一行的透明「标题栏」：我们的内容铺到了顶，空的系统工具栏拦不住点击，所以自己接：
/// 双击 = 系统设置「双击窗口标题栏以…」（填充 / 缩放 / 最小化 / 不执行，默认填充），按住拖 = 移动窗口。
/// 红黄绿在系统的标题栏层，比这层高，照样能点。
struct TitlebarArea: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { TitlebarView() }
    func updateNSView(_ v: NSView, context: Context) {}
}

final class TitlebarView: NSView {
    private static var restoreFrames: [ObjectIdentifier: NSRect] = [:]

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let w = window else { return }
        if event.clickCount == 2 {
            Self.doubleClick(w)
        } else {
            w.performDrag(with: event)
        }
    }

    static func doubleClick(_ w: NSWindow) {
        let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Fill"
        switch action {
        case "Minimize":
            w.performMiniaturize(nil)
        case "None", "Do Nothing":
            break
        case "Maximize", "Zoom":
            w.performZoom(nil)
        default:   // Fill：铺满屏幕可用区域，再双击回到原来大小
            guard let screen = w.screen else { return }
            let full = screen.visibleFrame
            let id = ObjectIdentifier(w)
            if abs(w.frame.width - full.width) < 2, abs(w.frame.height - full.height) < 2, let back = restoreFrames[id] {
                w.setFrame(back, display: true, animate: true)
                restoreFrames[id] = nil
            } else {
                restoreFrames[id] = w.frame
                w.setFrame(full, display: true, animate: true)
            }
        }
    }
}

/// 输入框：点在它以外的任何地方就退出输入（macOS 默认点空白处不会抢走焦点，用起来像“卡住了”）
enum ClickAwayToBlur {
    private static var installed = false
    static func install() {
        guard !installed else { return }
        installed = true
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { e in
            guard let w = e.window, let editor = w.firstResponder as? NSTextView, editor.isFieldEditor,
                  let content = w.contentView else { return e }
            let hit = content.hitTest(content.convert(e.locationInWindow, from: nil))
            // 点在正在输入的框里（光标、选字）就不管；点别处 → 退出输入
            var v: NSView? = hit
            while let cur = v { if cur === editor || cur === editor.delegate as? NSView { return e }; v = cur.superview }
            w.makeFirstResponder(nil)
            return e
        }
    }
}

/// 顶部双击（窗口层面接）：macOS 27 的工具栏会拦下标题栏中间的双击却什么都不做（论坛 FB24462749），
/// 点击到不了 TitlebarView，所以在事件进窗口之前就判断：在顶部那一行、不在红黄绿上、双击 → 按系统设置执行。
enum TitlebarDoubleClick {
    private static var installed = false
    static func install() {
        guard !installed else { return }
        installed = true
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { e in
            guard e.clickCount == 2, let w = e.window, w.styleMask.contains(.titled) else { return e }
            let p = e.locationInWindow
            let fromTop = w.frame.height - p.y
            guard fromTop >= 0, fromTop <= Space.toolbarRow else { return e }
            // 红黄绿那块不管（它们自己处理）
            for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                if let b = w.standardWindowButton(kind), b.convert(b.bounds, to: nil).insetBy(dx: -4, dy: -4).contains(p) { return e }
            }
            // 固定大小的窗口（设置）只认「最小化」
            let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Fill"
            if !w.styleMask.contains(.resizable) && action != "Minimize" { return nil }
            TitlebarView.doubleClick(w)
            return nil   // 吃掉这次双击，别再传给下面的内容
        }
    }
}
