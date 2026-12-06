// Grok Bot 按钮的各语言写法：从它自带的翻译表里读，界面是中文 / 日文 / 别的语言也认得出按钮。
//
// Grok Bot 的翻译在 app.asar 里各语言的 JS 文件中，格式是 "编号":[文字, ["占位名"], …]，
// 比如 "ejM5Ai":["Start voice chat"]、"ejM5Ai":["发起语音聊天"]、
// "wTHALK":["Return to the voice chat with ",["calleeName"]]。中文有时存成 \uXXXX 转义。
// 做法：先用英文原文找到编号（编号不写死，Grok Bot 换了编号也找得到），再把这个编号在所有语言里的写法收进来。
// 英文原文永远算数（读不到翻译表时退回只认英文）。Grok Bot 的 app.asar 变了（更新）就重读。

import AppKit
import Foundation

/// 桥要认的 Grok Bot 按钮
public enum GrokButton: String, CaseIterable, Sendable {
    case start          // 开始语音
    case hangUp         // 挂断
    case endAndChat     // 弹窗「End the current voice chat?」里的「End and chat」
    case cancel         // 同一个弹窗里的「Cancel」
    case returnToCall   // 「Return to the voice chat」/「Return to the voice chat with <bot>」
    case callError      // 不是按钮：通话出错时 Grok Bot 界面上的提示（12-03 B6，用来分「出错断了」和「它自己挂了」）

    /// 英文原文，写成翻译表里的样子（JSON 数组）。占位符的名字照抄，只用来定位编号
    var english: [String] {
        switch self {
        case .start: return [#"["Start voice chat"]"#]
        case .hangUp: return [#"["Hang up"]"#]
        case .endAndChat: return [#"["End and chat"]"#]
        case .cancel: return [#"["Cancel"]"#]
        case .returnToCall: return [#"["Return to the voice chat"]"#, #"["Return to the voice chat with ",["calleeName"]]"#]
        case .callError: return [#"["The call ended unexpectedly"]"#, #"["Voice chat failed"]"#, #"["The call failed"]"#]
        }
    }

    /// 日志里叫它什么
    public var label: String {
        switch self {
        case .start: return "Start voice chat"
        case .hangUp: return "Hang up"
        case .endAndChat: return "End and chat"
        case .cancel: return "Cancel"
        case .returnToCall: return "Return to the voice chat"
        case .callError: return "The call ended unexpectedly / Voice chat failed"
        }
    }
}

/// 一种写法：文字段和占位（占位 = 任意文字，比如 bot 名字）
public struct GrokPattern: Hashable, Sendable, CustomStringConvertible {
    enum Seg: Hashable { case lit(String), hole }
    let segs: [Seg]

    /// 从翻译表的一项（已解析的 JSON 数组）转过来：字符串 = 文字，其他（["calleeName"]、复数规则）= 占位
    init?(_ items: [Any]) {
        var s: [Seg] = []
        for it in items {
            if let t = it as? String {
                if t.isEmpty { continue }
                if case .lit(let prev)? = s.last { s[s.count - 1] = .lit(prev + t) } else { s.append(.lit(t)) }
            } else if s.last != .hole {
                s.append(.hole)
            }
        }
        guard s.contains(where: { if case .lit = $0 { return true } else { return false } }) else { return nil }
        segs = s
    }

    /// 按钮名字整个对得上：没有占位就要完全相同；有占位时文字段按顺序出现，头尾对齐
    public func matches(_ name: String) -> Bool {
        if segs.count == 1, case .lit(let t) = segs[0] { return name == t }
        var rest = Substring(name)
        for (i, seg) in segs.enumerated() {
            guard case .lit(let t) = seg else { continue }
            let first = i == 0, last = i == segs.count - 1
            if first {
                guard rest.hasPrefix(t) else { return false }
                rest = rest.dropFirst(t.count)
                if last { return rest.isEmpty }
            } else if last {
                return rest.hasSuffix(t)
            } else {
                guard let r = rest.range(of: t) else { return false }
                rest = rest[r.upperBound...]
            }
        }
        return true   // 以占位结尾
    }

    public var description: String {
        segs.map { if case .lit(let t) = $0 { return t } else { return "…" } }.joined()
    }
}

public enum GrokL10n {
    private static let lock = NSLock()
    private static var table: [GrokButton: [GrokPattern]] = [:]
    private static var stamp = ""            // app.asar 的路径 + 大小 + 修改时间；变了就重读
    private static var lastCheck = Date.distantPast
    /// 翻译表里没找到的按钮（这几个只认英文）
    public private(set) static var missing: [GrokButton] = []
    public private(set) static var version = ""

    /// 某个按钮的所有写法。还没读过就先读一次；之后重读靠桥每分钟调 refresh()（那里会记日志）
    public static func patterns(_ b: GrokButton) -> [GrokPattern] {
        lock.lock(); let empty = table.isEmpty; lock.unlock()
        if empty { refresh() }
        lock.lock(); defer { lock.unlock() }
        return table[b] ?? englishOnly(b)
    }

    public static func matches(_ b: GrokButton, _ name: String) -> Bool {
        patterns(b).contains { $0.matches(name) }
    }

    /// 看一下要不要重读。重读了就返回一句给日志的话，没重读返回 nil
    @discardableResult
    public static func refresh(force: Bool = false) -> String? {
        lock.lock()
        if !force && !table.isEmpty && Date().timeIntervalSince(lastCheck) < 30 { lock.unlock(); return nil }
        lastCheck = Date()
        lock.unlock()

        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: grokBundleID) else {
            lock.lock(); defer { lock.unlock() }
            if table.isEmpty { fillEnglishOnly(); return "⚠️ 没找到 Grok Bot（\(grokBundleID)），按钮只认英文" }
            return nil
        }
        let asar = app.appending(path: "Contents/Resources/app.asar")
        let attrs = try? FileManager.default.attributesOfItem(atPath: asar.path)
        let st = "\(asar.path)|\(attrs?[.size] ?? "")|\((attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        lock.lock()
        if !force && st == stamp && !table.isEmpty { lock.unlock(); return nil }
        lock.unlock()

        let ver = (Bundle(url: app)?.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "?"
        guard let data = try? Data(contentsOf: asar, options: .alwaysMapped) else {
            lock.lock(); defer { lock.unlock() }
            fillEnglishOnly(); stamp = st; version = ver
            return "⚠️ 读不到 Grok Bot \(ver) 的 app.asar，按钮只认英文（界面不是英文时会点不到）"
        }
        var t: [GrokButton: [GrokPattern]] = [:]
        var miss: [GrokButton] = []
        for b in GrokButton.allCases {
            var ids = Set<String>()
            for en in b.english { ids.formUnion(findIDs(data, english: en)) }
            var pats = englishOnly(b)
            for id in ids.sorted() {
                for p in entries(data, id: id) where !pats.contains(p) { pats.append(p) }
            }
            if ids.isEmpty { miss.append(b) }
            t[b] = pats
        }
        lock.lock(); defer { lock.unlock() }
        table = t; missing = miss; stamp = st; version = ver
        let counts = GrokButton.allCases.map { "\($0.label) \(t[$0]?.count ?? 0) 种" }.joined(separator: "、")
        if miss.isEmpty { return "读了 Grok Bot \(ver) 的翻译表：\(counts)" }
        return "⚠️ Grok Bot \(ver) 的翻译表里找不到「\(miss.map(\.label).joined(separator: "」「"))」（Grok Bot 更新后界面变了，Jarvis 要更新），这几个按钮只认英文"
    }

    private static func englishOnly(_ b: GrokButton) -> [GrokPattern] {
        b.english.compactMap { parseArray(Data($0.utf8)).flatMap(GrokPattern.init) }
    }

    private static func fillEnglishOnly() {
        table = Dictionary(uniqueKeysWithValues: GrokButton.allCases.map { ($0, englishOnly($0)) })
        missing = GrokButton.allCases
    }

    /// 找 "编号":<英文原文> 的所有编号
    static func findIDs(_ data: Data, english: String) -> Set<String> {
        let needle = Data(("\":" + english).utf8)
        var ids = Set<String>()
        var from = data.startIndex
        while let r = data.range(of: needle, in: from..<data.endIndex) {
            from = r.upperBound
            // 往回找编号开头的引号；编号只含字母数字和 _ -
            var i = r.lowerBound - 1
            let floor = max(data.startIndex, r.lowerBound - 32)
            while i >= floor, isIDByte(data[i]) { i -= 1 }
            guard i >= floor, data[i] == UInt8(ascii: "\""), i + 1 < r.lowerBound else { continue }
            if let id = String(data: data[(i + 1)..<r.lowerBound], encoding: .ascii) { ids.insert(id) }
        }
        return ids
    }

    private static func isIDByte(_ c: UInt8) -> Bool {
        (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95 || c == 45
    }

    /// 这个编号在所有语言里的写法
    static func entries(_ data: Data, id: String) -> [GrokPattern] {
        let needle = Data("\"\(id)\":[".utf8)
        var out: [GrokPattern] = []
        var from = data.startIndex
        while let r = data.range(of: needle, in: from..<data.endIndex) {
            from = r.upperBound
            let start = r.upperBound - 1   // 指向 [
            guard let end = arrayEnd(data, start),
                  let p = parseArray(data[start...end]).flatMap(GrokPattern.init) else { continue }
            if !out.contains(p) { out.append(p) }
        }
        return out
    }

    /// 从 [ 开始找配对的 ]，跳过字符串里的括号。最多看 4KB
    private static func arrayEnd(_ data: Data, _ start: Data.Index) -> Data.Index? {
        var depth = 0, inStr = false, esc = false
        var i = start
        let limit = min(data.endIndex, start + 4096)
        while i < limit {
            let c = data[i]
            if inStr {
                if esc { esc = false } else if c == UInt8(ascii: "\\") { esc = true } else if c == UInt8(ascii: "\"") { inStr = false }
            } else if c == UInt8(ascii: "\"") {
                inStr = true
            } else if c == UInt8(ascii: "[") {
                depth += 1
            } else if c == UInt8(ascii: "]") {
                depth -= 1
                if depth == 0 { return i }
            }
            i += 1
        }
        return nil
    }

    private static func parseArray(_ d: Data) -> [Any]? {
        try? JSONSerialization.jsonObject(with: Data(d), options: [.fragmentsAllowed]) as? [Any]
    }
}
