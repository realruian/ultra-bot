// 设置检查只读设备、时间和会话标识，不保存对话内容。
import Foundation

enum TrialProgress: Int, Comparable {
    case ready, heard, replied
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    static func seed(_ chats: [[String: Any]], device: String, since: Double) -> Self {
        guard !device.isEmpty else { return .ready }
        var heard = Set<String>()
        for line in chats {
            guard let timestamp = line["ts"] as? NSNumber, timestamp.doubleValue > since,
                  let id = line["device"] as? String, id.lowercased() == device.lowercased(),
                  let session = line["session"] as? String, !session.isEmpty,
                  let role = line["role"] as? String else { continue }
            let tag = line["tag"] as? String ?? ""
            if role == "user", tag.isEmpty { heard.insert(session) }
            if role == "assistant", (tag.isEmpty || tag == "秒回"), heard.contains(session) {
                return .replied
            }
        }
        return heard.isEmpty ? .ready : .heard
    }
}

enum SetupCheck {
    static func inApplications(_ path: String, home: String) -> Bool {
        path.hasPrefix("/Applications/") || path.hasPrefix(home + "/Applications/")
    }

    // 未知状态不能显示为「已放行」。允许本机服务不代表设备能访问，最终以请求到达为准。
    enum Firewall { case unknown, off, allowed, blocked }
    static func firewall(state: String, rule: String) -> Firewall {
        let s = state.lowercased(), r = rule.lowercased()
        if s.contains("disabled") || s.contains("state = 0") { return .off }
        if s.contains("state = 2") { return .blocked }
        guard s.contains("enabled") || s.contains("state = 1") else { return .unknown }
        if r.contains("not permitted") || r.contains("blocked from") || r.contains("deny incoming") { return .blocked }
        if r.contains("permitted to") || r.contains("allowed to") { return .allowed }
        return .unknown
    }
}
