// 按名字点 App 里的按钮（辅助功能），不抢前台。
//
// 坑：Electron 要先设 AXManualAccessibility 才暴露网页里的元素；
// Grok Bot 的按钮名字在 AXDescription，AXTitle 是空字符串；锁屏时找不到按钮。

import AppKit
import ApplicationServices

public enum AX {
    static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    public static var isTrusted: Bool { AXIsProcessTrusted() }

    /// 没有权限时让系统弹出"打开辅助功能设置"的提示
    @discardableResult
    public static func requestTrust() -> Bool {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(opts)
    }

    /// 在 App 里找按钮。exact=false 时名字包含 title 就算。
    public static func findButton(_ bundleID: String, _ title: String, exact: Bool = true) -> AXUIElement? {
        findButton(bundleID) { exact ? $0 == title : $0.contains(title) }
    }

    /// 在 App 里找第一个名字（AXTitle 或 AXDescription）满足 match 的按钮。整个 App 的界面树按层找，最多看 5000 个元素。
    public static func findButton(_ bundleID: String, where match: (String) -> Bool) -> AXUIElement? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier else { return nil }
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var queue: [AXUIElement] = [root]
        var seen = 0
        while !queue.isEmpty && seen < 5000 {
            let e = queue.removeFirst()
            seen += 1
            if (attr(e, kAXRoleAttribute) as? String) == kAXButtonRole as String {
                let names = [kAXTitleAttribute, kAXDescriptionAttribute].compactMap { attr(e, $0) as? String }
                if names.contains(where: match) { return e }
            }
            if let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] { queue.append(contentsOf: kids) }
        }
        return nil
    }

    /// 界面上有没有一段文字满足 match（看所有元素的 AXValue / AXTitle / AXDescription，不只按钮）。最多看 5000 个元素
    public static func hasText(_ bundleID: String, where match: (String) -> Bool) -> String? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier else { return nil }
        let root = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        var queue: [AXUIElement] = [root]
        var seen = 0
        while !queue.isEmpty && seen < 5000 {
            let e = queue.removeFirst()
            seen += 1
            for a in [kAXValueAttribute, kAXTitleAttribute, kAXDescriptionAttribute] {
                if let s = attr(e, a) as? String, !s.isEmpty, match(s) { return s }
            }
            if let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] { queue.append(contentsOf: kids) }
        }
        return nil
    }

    /// 按菜单栏路径点菜单项（如 ["View", "Reload"]），不激活 App。菜单栏是原生控件，网页界面卡住不刷新时也读得到。
    @discardableResult
    public static func pressMenu(_ bundleID: String, _ path: [String]) -> Bool {
        guard !path.isEmpty,
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier,
              let barRef = attr(AXUIElementCreateApplication(pid), kAXMenuBarAttribute) else { return false }
        var cur = barRef as! AXUIElement
        for (i, name) in path.enumerated() {
            guard let kids = attr(cur, kAXChildrenAttribute) as? [AXUIElement],
                  let hit = kids.first(where: { (attr($0, kAXTitleAttribute) as? String) == name }) else { return false }
            if i == path.count - 1 { return AXUIElementPerformAction(hit, kAXPressAction as CFString) == .success }
            guard let menu = (attr(hit, kAXChildrenAttribute) as? [AXUIElement])?.first else { return false }
            cur = menu
        }
        return false
    }

    /// 按快捷键找菜单项（如 ⌘R），不看菜单名字：界面是中文时「View → Reload」叫别的名字。
    /// modifiers 是系统的 AXMenuItemCmdModifiers：0 = 只按 ⌘，1 = ⇧⌘，2 = ⌥⌘，4 = ⌃⌘。返回菜单项和它的名字
    public static func findMenuItem(_ bundleID: String, cmdChar: String, modifiers: Int = 0) -> (item: AXUIElement, title: String)? {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier,
              let barRef = attr(AXUIElementCreateApplication(pid), kAXMenuBarAttribute) else { return nil }
        // 菜单栏 → 顶层菜单（File / View…）→ 菜单 → 菜单项 → 子菜单…，最多 4 层
        func search(_ e: AXUIElement, _ depth: Int) -> (AXUIElement, String)? {
            guard depth < 8, let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
            for k in kids {
                if (attr(k, kAXRoleAttribute) as? String) == kAXMenuItemRole as String,
                   (attr(k, "AXMenuItemCmdChar") as? String)?.uppercased() == cmdChar.uppercased(),
                   (attr(k, "AXMenuItemCmdModifiers") as? Int ?? 0) == modifiers {
                    return (k, attr(k, kAXTitleAttribute) as? String ?? "")
                }
                if let hit = search(k, depth + 1) { return hit }
            }
            return nil
        }
        return search(barRef as! AXUIElement, 0)
    }

    /// 按快捷键点菜单项；点到了返回它的名字
    @discardableResult
    public static func pressMenuItem(_ bundleID: String, cmdChar: String, modifiers: Int = 0) -> String? {
        guard let (item, title) = findMenuItem(bundleID, cmdChar: cmdChar, modifiers: modifiers),
              AXUIElementPerformAction(item, kAXPressAction as CFString) == .success else { return nil }
        return title
    }

    /// Mac 现在是不是锁屏。锁屏时读不到也点不了别的 App 的按钮
    public static var screenLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// 把最小化的窗口还原出来（不激活 App、不抢键盘焦点）。返回 true = 刚还原了至少一个。
    /// Electron 窗口最小化时界面信息不更新，读到的按钮是过期的（2026-11-30 审查：7 通里 3 通因此没挂断）。
    @discardableResult
    public static func unminimize(_ bundleID: String) -> Bool {
        guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.processIdentifier else { return false }
        let root = AXUIElementCreateApplication(pid)
        guard let wins = attr(root, kAXWindowsAttribute) as? [AXUIElement] else { return false }
        var did = false
        for w in wins where (attr(w, kAXMinimizedAttribute) as? Bool) == true {
            if AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success { did = true }
        }
        return did
    }

    @discardableResult
    public static func press(_ bundleID: String, _ title: String, exact: Bool = true) -> Bool {
        guard let b = findButton(bundleID, title, exact: exact) else { return false }
        return AXUIElementPerformAction(b, kAXPressAction as CFString) == .success
    }

    @discardableResult
    public static func press(_ bundleID: String, where match: (String) -> Bool) -> Bool {
        guard let b = findButton(bundleID, where: match) else { return false }
        return AXUIElementPerformAction(b, kAXPressAction as CFString) == .success
    }
}
