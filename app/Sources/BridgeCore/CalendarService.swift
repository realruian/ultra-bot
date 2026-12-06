// 12-04 日历：服务器（和 Codex）问日程走这里。用系统 EventKit 读，重复日程按每一次展开
// （原来 Codex 用 AppleScript 读：重复日程只按第一次的日期筛、对整个 App 查 every event 报 -1728、脚本没跑完就说没有日程）。
// 权限给 Jarvis.app 一次就一直有效（服务器是 launchd 起的 Python，系统不给它弹授权框）。
//
// 接口（只开在本机 127.0.0.1:47801，跟通话桥 47800 分开）：
//   GET /calendar?from=YYYY-MM-DD&days=N   N 默认 1，最多 62；from 默认今天
//     → 200 {"ok":true,"from":"2026-12-04","days":1,"events":[{"title","calendar","start","end","all_day","location"}]}
//       start / end 是本地时间 "2026-12-04 18:00"；按开始时间排好；跨天的日程只要和这段时间有交集就算
//     → 403 {"ok":false,"error":"no_access","status":"denied|notDetermined|…"}  没给日历权限
//   GET /calendar/status → {"ok":true,"status":"fullAccess"}

import EventKit
import Foundation
import Network

public final class CalendarService: @unchecked Sendable {
    public static let shared = CalendarService()
    public static let port: UInt16 = 47801

    private let store = EKEventStore()
    private let queue = DispatchQueue(label: "jarvis.calendar")
    private var listener: NWListener?
    public var onLog: ((String) -> Void)?

    public static var status: EKAuthorizationStatus { EKEventStore.authorizationStatus(for: .event) }
    public static var hasAccess: Bool { status == .fullAccess }

    public static func statusName(_ s: EKAuthorizationStatus) -> String {
        switch s {
        case .fullAccess: return "fullAccess"
        case .writeOnly: return "writeOnly"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "notDetermined"
        @unknown default: return "unknown"
        }
    }

    /// 弹系统授权框（只在没决定过时弹；拒绝过的只能去系统设置里开）
    public func requestAccess(_ done: @escaping @Sendable (Bool) -> Void) {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            if granted { self?.queue.async { self?.store.reset() } }
            done(granted)
        }
    }

    public func start() {
        guard listener == nil else { return }
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: Self.port)!)
            params.allowLocalEndpointReuse = true
            let l = try NWListener(using: params)
            l.newConnectionHandler = { [weak self] c in self?.serve(c) }
            l.stateUpdateHandler = { [weak self] st in
                if case .failed(let e) = st { self?.onLog?("日历接口启动失败：\(e)") }
                if case .ready = st { self?.onLog?("日历接口已启动 127.0.0.1:\(Self.port)") }
            }
            l.start(queue: queue)
            listener = l
        } catch {
            onLog?("日历接口启动失败：\(error)")
        }
    }

    // MARK: HTTP（只认 GET，一个连接一问一答）

    private func serve(_ c: NWConnection) {
        c.start(queue: queue)
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
            guard let self else { c.cancel(); return }
            let head = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let parts = (head.split(separator: "\r\n").first ?? "").split(separator: " ")
            let (code, body): (Int, [String: Any])
            if parts.count >= 2, parts[0] == "GET", let url = URLComponents(string: String(parts[1])) {
                (code, body) = self.handle(url)
            } else {
                (code, body) = (400, ["ok": false, "error": "bad_request"])
            }
            let json = (try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])) ?? Data()
            let reason = [200: "OK", 400: "Bad Request", 403: "Forbidden", 404: "Not Found"][code] ?? "OK"
            var out = Data("HTTP/1.1 \(code) \(reason)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(json.count)\r\nConnection: close\r\n\r\n".utf8)
            out.append(json)
            c.send(content: out, completion: .contentProcessed { _ in c.cancel() })
        }
    }

    private func handle(_ url: URLComponents) -> (Int, [String: Any]) {
        let q = Dictionary((url.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { a, _ in a })
        switch url.path {
        case "/calendar/status":
            return (200, ["ok": true, "status": Self.statusName(Self.status)])
        case "/calendar":
            guard Self.hasAccess else {
                return (403, ["ok": false, "error": "no_access", "status": Self.statusName(Self.status)])
            }
            let cal = Calendar.current
            let dayFmt = DateFormatter()
            dayFmt.calendar = cal
            dayFmt.locale = Locale(identifier: "en_US_POSIX")
            dayFmt.dateFormat = "yyyy-MM-dd"
            var start = cal.startOfDay(for: Date())
            if let f = q["from"], !f.isEmpty {
                guard let d = dayFmt.date(from: f) else { return (400, ["ok": false, "error": "bad_from"]) }
                start = cal.startOfDay(for: d)
            }
            let days = max(1, min(62, Int(q["days"] ?? "") ?? 1))
            guard let end = cal.date(byAdding: .day, value: days, to: start) else { return (400, ["ok": false, "error": "bad_days"]) }
            let timeFmt = DateFormatter()
            timeFmt.calendar = cal
            timeFmt.locale = Locale(identifier: "en_US_POSIX")
            timeFmt.dateFormat = "yyyy-MM-dd HH:mm"
            let pred = store.predicateForEvents(withStart: start, end: end, calendars: nil)
            let events = store.events(matching: pred).sorted { $0.startDate < $1.startDate }.map { e -> [String: Any] in
                [
                    "title": e.title ?? "",
                    "calendar": e.calendar?.title ?? "",
                    "start": timeFmt.string(from: e.startDate),
                    "end": timeFmt.string(from: e.endDate),
                    "all_day": e.isAllDay,
                    "location": e.location ?? "",
                ]
            }
            return (200, ["ok": true, "from": dayFmt.string(from: start), "days": days, "events": events])
        default:
            return (404, ["ok": false, "error": "not_found"])
        }
    }
}
