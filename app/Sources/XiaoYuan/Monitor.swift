// 监控：把叫醒、接通、通话结束、出问题记成「事件」（存在本机，保留 30 天），能自己修的先自己修，修不好发系统通知。
// 全在 App 里做，不改服务器。
//
// 事件从哪来：
//   设备上线（= 被叫醒，小智板子只在对话时连服务器）→ PanelStore 收到的状态
//   接通 / 通话结束 / 接线出错 → 接线桥 Bridge.onEvent
//   Grok Bot 没开、没权限、服务器没响应 → AppModel 每 3 秒的前提检查

import AppKit
import Foundation
import Observation
import UserNotifications

struct Ev: Codable, Identifiable, Equatable {
    var id = UUID()
    var ts: Double
    var src: String          // 设备 id，或 grok / server / app
    var srcName: String
    var srcKind: String = "" // 设备形状（round / watch / square），画头像用；非设备为空
    var text: String
    var detail: String? = nil
    var value: Double? = nil // 秒：接通用了多久 / 通话多长
    var bad = false
    var fixed: String? = nil // 「已自动重开」等，绿色小标
}

@MainActor
@Observable
final class Monitor {
    static let shared = Monitor()

    private(set) var events: [Ev] = []          // 新的在前

    // 设置（UserDefaults）
    private var prefTick = 0
    private func flag(_ k: String, _ d: Bool) -> Bool { _ = prefTick; return UserDefaults.standard.object(forKey: k) as? Bool ?? d }
    var autoGrok: Bool { get { flag("monitor.autoGrok", true) } set { UserDefaults.standard.set(newValue, forKey: "monitor.autoGrok"); prefTick += 1 } }
    var autoServer: Bool { get { flag("monitor.autoServer", true) } set { UserDefaults.standard.set(newValue, forKey: "monitor.autoServer"); prefTick += 1 } }
    var notify: Bool {
        get { flag("monitor.notify", true) }
        set { UserDefaults.standard.set(newValue, forKey: "monitor.notify"); prefTick += 1; if newValue { askNotifyPermission() } }
    }
    /// 设备多少小时没连上就提醒；0 = 不提醒
    var offlineHours: Int {
        get { _ = prefTick; return UserDefaults.standard.integer(forKey: "monitor.offlineHours") }
        set { UserDefaults.standard.set(newValue, forKey: "monitor.offlineHours"); prefTick += 1 }
    }

    private let file: URL = {
        ServerHost.dataDir.appending(path: "events.json")   // 跟着在用的服务器走（C2：安装包的在 Jarvis/data）
    }()

    // 叫醒 → 接通 → 结束 的跟踪
    private var lastOnline: [String: Bool] = [:]
    /// 叫醒了、还没等到结果的设备，早的在前。两台设备会同时听到「Jarvis」，所以是一个列表：
    /// 先叫醒的那台接通，后面的被桥回占线（2026-11-30：原来只记一台，占线的那台 15 秒后被误记成「叫醒后没接通」）
    private var pendingWakes: [(dev: Dev, at: Double)] = []
    /// Seed：叫醒那条事件 + 叫醒时刻，设备第一次说话时把用时写回去（12-06：原来 Seed 没有接通用时，「平均接通」一直是「—」）
    private var seedWakes: [String: (ev: UUID, at: Double)] = [:]
    private var seedCallStart: [String: Double] = [:]
    private var busyMarks: [Double] = []          // 桥回了占线、还没对上是哪台设备的时间
    private var callDev: Dev? = nil
    private var callStart: Double? = nil
    var callStartedAt: Double? { callStart }      // 总览大卡显示通话多久
    var callDevName: String? { callDev?.name }

    // 前提问题的跟踪：问题 id → (事件 id, 出现时间, 是否已尝试自动修, 是否已通知)
    private struct Open { var ev: UUID; var since: Double; var tried: Double?; var notified: Bool }
    private var open: [String: Open] = [:]
    private var seenSince: [String: Double] = [:]          // 问题 id → 第一次看到的时间
    private var lastServerRestart: Double = 0
    /// 设备 id → 已为哪次 lastSeen 提醒过。存在 UserDefaults：只放内存的话每次重启 App 都会再提醒一遍
    private var offlineNotified: [String: Double] = UserDefaults.standard.dictionary(forKey: "monitor.offlineNotified") as? [String: Double] ?? [:]

    private init() { load() }

    // MARK: 存取

    private func load() {
        guard let d = try? Data(contentsOf: file), let list = try? JSONDecoder().decode([Ev].self, from: d) else { return }
        events = list
        prune()
    }

    private func save() {
        let snapshot = events
        let url = file
        // 一条串行队列按顺序写：原来每次各起一个后台任务，同一秒改两次时旧的可能后写完、盖掉新的（2026-11-30 审查）
        Self.saveQueue.async {
            if let d = try? JSONEncoder().encode(snapshot) { try? d.write(to: url, options: .atomic) }
        }
    }

    private func prune() {
        let cutoff = Date().timeIntervalSince1970 - 30 * 86400
        events.removeAll { $0.ts < cutoff }
        // 12-06 起「不在同一网络」只提示、不记事件；之前记下的多是关机设备的误报，一并清掉（不再算进今天问题）
        events.removeAll { $0.src == "app" && $0.text.hasSuffix("与 Mac 不在同一网络") }
    }

    @discardableResult
    private func add(_ e: Ev) -> UUID {
        events.insert(e, at: 0)
        prune()
        save()
        return e.id
    }

    private func update(_ id: UUID, _ f: (inout Ev) -> Void) {
        guard let i = events.firstIndex(where: { $0.id == id }) else { return }
        f(&events[i]); save()
    }

    private static var now: Double { Date().timeIntervalSince1970 }
    private static let saveQueue = DispatchQueue(label: "jarvis.events.save", qos: .utility)

    // MARK: 设备（PanelStore 每收到一份状态调一次）

    func devicesChanged(_ devs: [Dev], provider: String) {
        for d in devs {
            let was = lastOnline[d.id]
            lastOnline[d.id] = d.online
            if was == false && d.online {          // 刚上线 = 刚被叫醒（App 刚打开时的第一份不算）
                if provider != "grokcall" {           // Seed：上线就是接上了；接通用时 = 到设备第一次说话
                    let id = add(Ev(ts: Self.now, src: d.id, srcName: d.name, srcKind: d.kind, text: "叫醒"))
                    seedWakes[d.id] = (id, Self.now)
                    seedCallStart[d.id] = Self.now
                } else {
                    pendingWakes.removeAll { $0.dev.id == d.id }
                    pendingWakes.append((d, Self.now))
                }
            }
            if provider != "grokcall" {
                if d.online, d.mode == "speaking", let w = seedWakes[d.id] {
                    let secs = Self.now - w.at
                    if secs < 20 { update(w.ev) { $0.value = secs } }
                    seedWakes[d.id] = nil
                }
                if was == true && !d.online, let st = seedCallStart.removeValue(forKey: d.id) {   // 下线 = 这通结束
                    seedWakes[d.id] = nil
                    add(Ev(ts: Self.now, src: d.id, srcName: d.name, srcKind: d.kind, text: "通话结束", value: Self.now - st))
                }
            }
        }
        matchBusy()
    }

    /// 把桥的「占线」对到设备上。桥只知道又来了一个连接，不知道是哪台；设备上线的消息可能比它早也可能晚到，两边都调这里。
    /// 通话已经接通：这几秒里新叫醒的就是被占线的。还在拨号：最早叫醒的那台是在拨的，后面的才是。
    private func matchBusy() {
        while let mark = busyMarks.first {
            let pool = callDev == nil ? Array(pendingWakes.dropFirst()) : pendingWakes
            guard let hit = pool.last(where: { $0.at >= mark - 3 }) else { return }
            pendingWakes.removeAll { $0.dev.id == hit.dev.id }
            busyMarks.removeFirst()
            add(Ev(ts: mark, src: hit.dev.id, srcName: hit.dev.name, srcKind: hit.dev.kind, text: "占线", detail: "另一台设备正在通话"))
        }
    }

    // MARK: 接线桥事件

    func bridgeEvent(_ obj: [String: Any]) {
        let name = obj["event"] as? String ?? ""
        let t = Self.now
        PanelStore.shared.onboardEvent(name, obj)
        switch name {
        case "call_started":
            if obj["again"] as? Bool == true { return }
            let p = pendingWakes.isEmpty ? nil : pendingWakes.removeFirst()
            let d = p?.dev ?? PanelStore.shared.devices.first { $0.online } ?? PanelStore.shared.curDev
            let wait = p.map { t - $0.at }
            callDev = d; callStart = t
            add(Ev(ts: t, src: d?.id ?? "app", srcName: d?.name ?? "Jarvis", srcKind: d?.kind ?? "", text: "叫醒，接通 Grok Bot", value: wait))
        case "call_ended":
            let reason = obj["reason"] as? String ?? ""
            let d = callDev
            add(Ev(ts: t, src: d?.id ?? "app", srcName: d?.name ?? "Jarvis", srcKind: d?.kind ?? "",
                   text: "通话结束", detail: reason == "dropped" ? "Grok Bot 挂断" : "设备挂断",
                   value: callStart.map { t - $0 }))
            callDev = nil; callStart = nil
        case "error":
            let msg = obj["msg"] as? String ?? "Grok Bot 通话出错"
            // 已经接通了（比如接通后发现麦克风不是 BlackHole）：是通话出错，不是「没接通」，不拉低接通率
            if let d = callDev {
                add(Ev(ts: t, src: d.id, srcName: d.name, srcKind: d.kind, text: "通话出错", detail: msg, bad: true))
                post("\(d.name)通话出错", msg)
                return
            }
            let d = pendingWakes.isEmpty ? nil : pendingWakes.removeFirst().dev
            add(Ev(ts: t, src: d?.id ?? "app", srcName: d?.name ?? "Grok Bot 通话", srcKind: d?.kind ?? "", text: "叫醒后没接通", detail: msg, bad: true))
            post("\(d?.name ?? "Jarvis")未接通", msg)
        case "busy":
            busyMarks.append(t)
            matchBusy()
        case "false_drop":
            // 桥报了对方挂断，之后发现通话还开着并补挂了。记下来，用来数误判有多少
            let secs = (obj["after"] as? NSNumber)?.intValue ?? 0
            add(Ev(ts: t, src: "grok", srcName: "Grok Bot", text: "误判对方挂断", detail: "\(secs) 秒后补挂断"))
        default: break
        }
    }

    // MARK: 每 3 秒（AppModel.refresh 之后）

    func tick() {
        let app = AppModel.shared
        let t = Self.now

        // 叫醒了但 15 秒没接通（服务器那边 12 秒拨不通会放弃）
        for p in pendingWakes where t - p.at > 15 {
            add(Ev(ts: t, src: p.dev.id, srcName: p.dev.name, srcKind: p.dev.kind, text: "叫醒后没接通",
                   detail: "Grok Bot 15 秒内未接听", bad: true))
            post("\(p.dev.name)未接通", "Grok Bot 15 秒内未接听。")
        }
        pendingWakes.removeAll { t - $0.at > 15 }
        // 占线了但 6 秒还没对上设备（那台本来就连着，没有“刚上线”这一下）：照样记一条，不写是哪台
        for mark in busyMarks where t - mark > 6 {
            add(Ev(ts: mark, src: "app", srcName: "另一台设备", text: "占线", detail: "另一台设备正在通话"))
        }
        busyMarks.removeAll { t - $0 > 6 }

        // 前提问题：新出现的记一条；能自动修的先修；修不好的通知
        // 锁屏、不在同一网络不算问题：只在底部提示，不记事件、不发通知（原来每次离开电脑都弹「Mac 已锁屏」，今日问题数也被灌水）。
        // 接线桥出错由它自己的 error 事件记、发通知，这里不再重复一条
        var current = app.problems.filter { $0.id != "lock" && $0.id != "bridge" && !$0.id.hasPrefix("net-") }.map { ($0.id, $0) }   // 不在同一网络：只提示，不记事件（12-06：反复出现 / 恢复灌满事件页）
        if !app.serverReachable && !current.contains(where: { $0.0 == "server" }) {
            current.append(("server", Check(id: "server", title: "服务器未运行", detail: "", fix: .restartServer)))
        }
        let ids = Set(current.map(\.0))
        // 防误报：App 刚启动时第一次检查常常还没连上服务器；问题要连续存在 6 秒以上才算
        for id in seenSince.keys where !ids.contains(id) { seenSince[id] = nil }
        for (id, _) in current where seenSince[id] == nil { seenSince[id] = t }
        for (id, c) in current where open[id] == nil && t - (seenSince[id] ?? t) >= 6 {
            let src = id == "grok" ? "grok" : id == "server" ? "server" : "app"
            let name = id == "grok" ? "Grok Bot" : id == "server" ? "服务器" : "Jarvis App"
            let ev = add(Ev(ts: t, src: src, srcName: name, text: c.title, detail: c.detail.isEmpty ? nil : c.detail, bad: true))
            open[id] = Open(ev: ev, since: t, tried: nil, notified: false)
        }
        for (id, c) in current {
            guard var o = open[id] else { continue }
            let canFix = (id == "grok" && autoGrok) || (id == "server" && autoServer)
            if canFix && o.tried == nil && t - o.since >= (id == "server" ? 30 : 5) {
                if id == "server" && t - lastServerRestart < 120 { continue }
                o.tried = t
                if id == "server" { lastServerRestart = t }
                app.perform(id == "grok" ? .openGrokBot : .restartServer)
                update(o.ev) { $0.fixed = id == "grok" ? "正在重新打开…" : "正在重启…" }
            }
            // 修不了的马上通知；自动修了 60 秒还没好再通知
            let shouldNotify = !canFix || (o.tried.map { t - $0 > 60 } ?? false)
            if shouldNotify && !o.notified {
                o.notified = true
                if o.tried != nil { update(o.ev) { $0.fixed = nil; $0.detail = "需要处理" } }
                post(c.title, o.tried != nil ? (id == "grok" ? "无法自动重新打开。请手动打开。" : "无法自动重启。请打开 Jarvis 查看。")
                              : (c.detail.isEmpty ? "请打开 Jarvis 查看。" : c.detail))
            }
            open[id] = o
        }
        for (id, o) in open where !ids.contains(id) {   // 问题消失
            let secs = Int(t - o.since)
            update(o.ev) {
                if o.tried != nil && !o.notified {
                    $0.fixed = id == "grok" ? "已重新打开" : "已重启"
                    $0.detail = "\(secs) 秒后恢复"
                } else {
                    $0.fixed = "已恢复"
                    $0.detail = ($0.detail.map { $0 + " · " } ?? "") + "\(secs) 秒后恢复"
                }
            }
            open[id] = nil
        }

        // 设备太久没连上
        let hours = offlineHours
        if hours > 0 {
            let now = PanelStore.shared.snap.now
            // 看「最后一次联系」：待机的手表只来取名单、不更新 last_seen，原来正常待机 N 小时就误报
            for d in PanelStore.shared.devices where !d.reachable && d.lastContact > 0 {
                if now - d.lastContact > Double(hours) * 3600 && offlineNotified[d.id] != d.lastContact {
                    offlineNotified[d.id] = d.lastContact
                    UserDefaults.standard.set(offlineNotified, forKey: "monitor.offlineNotified")
                    add(Ev(ts: t, src: d.id, srcName: d.name, srcKind: d.kind, text: "\(hours) 小时未连接", bad: true))
                    post("\(d.name) \(hours) 小时未连接", "请检查电量和 Wi‑Fi。")
                }
            }
        }
    }

    // MARK: 统计（今天）

    struct Today {
        var wakes = 0; var connected = 0; var avg: Double? = nil; var slowest: Double? = nil; var problems = 0; var problemsFixed = true; var perDevice: [(String, Int)] = []
        // 总览点阵图用
        var wakeBins = [Int](repeating: 0, count: 12)   // 每 2 小时叫醒几次
        var waits: [Double] = []                         // 今天每次接通用了几秒，早的在前
        var problemHours = Set<Int>()                    // 哪几个小时出过问题
        var problemCounts = [Int](repeating: 0, count: 24) // 每小时出问题几次
        var wakeHours = [Int](repeating: 0, count: 24)    // 每小时叫醒几次（设备页小图）
        var serverBadHours = Set<Int>()                  // 哪几个小时服务器出过问题
        var hourNow = 0
    }

    var today: Today { stats(dayOffset: 0) }
    var yesterday: Today { stats(dayOffset: 1) }

    /// 某一天（0 = 今天，1 = 昨天…）的统计
    /// device 给了就只算这台设备的事件（设备页用）
    func stats(dayOffset: Int, device: String? = nil) -> Today {
        let cal = Calendar.current
        let day = cal.date(byAdding: .day, value: -dayOffset, to: cal.startOfDay(for: Date()))!
        let start = day.timeIntervalSince1970, end = cal.date(byAdding: .day, value: 1, to: day)!.timeIntervalSince1970
        let list = events.filter { $0.ts >= start && $0.ts < end && (device == nil || $0.src == device) }
        var r = Today()
        let wakes = list.filter { Self.wakeResult($0) != nil }
        r.wakes = wakes.count
        let ok = list.filter(Self.isConnect)
        r.connected = wakes.filter { Self.wakeResult($0) == true }.count   // 不走 Grok Bot 的单纯叫醒也算成功，和 rate(days:) 同一口径
        let waits = ok.compactMap(\.value)
        if !waits.isEmpty { r.avg = waits.reduce(0, +) / Double(waits.count); r.slowest = waits.max() }
        let bad = list.filter(\.bad)
        r.problems = bad.count
        r.problemsFixed = bad.allSatisfy { ($0.fixed ?? "").hasPrefix("已") }
        var per: [String: Int] = [:]
        var order: [String] = []
        for w in wakes.reversed() { if per[w.srcName] == nil { order.append(w.srcName) }; per[w.srcName, default: 0] += 1 }
        r.perDevice = order.map { ($0, per[$0]!) }
        func hour(_ ts: Double) -> Int { cal.component(.hour, from: Date(timeIntervalSince1970: ts)) }
        for w in wakes { r.wakeBins[hour(w.ts) / 2] += 1; r.wakeHours[hour(w.ts)] += 1 }
        r.waits = ok.reversed().compactMap(\.value)
        for b in bad { r.problemHours.insert(hour(b.ts)); r.problemCounts[hour(b.ts)] += 1; if b.src == "server" { r.serverBadHours.insert(hour(b.ts)) } }
        r.hourNow = dayOffset == 0 ? cal.component(.hour, from: Date()) : 23
        return r
    }

    /// 带接通用时的事件：Grok Bot 接通，或 Seed 叫醒后记到了第一次说话
    static func isConnect(_ e: Ev) -> Bool { e.text == "叫醒，接通 Grok Bot" || (e.text == "叫醒" && e.value != nil) }

    /// 叫醒事件的结果：true 接通（或不走 Grok Bot 时的单纯叫醒），false 没接通；不是叫醒返回 nil
    static func wakeResult(_ e: Ev) -> Bool? {
        switch e.text {
        case "叫醒，接通 Grok Bot", "叫醒": return true
        case "叫醒后没接通": return false
        default: return nil
        }
    }

    /// 最近 days 天（往前错开 offsetDays 天）的接通率
    func rate(days: Int, offsetDays: Int = 0, device: String? = nil) -> Double? {
        let now = Date().timeIntervalSince1970
        let end = now - Double(offsetDays) * 86400, start = end - Double(days) * 86400
        let r = events.filter { $0.ts >= start && $0.ts < end && (device == nil || $0.src == device) }.compactMap(Self.wakeResult)
        return r.isEmpty ? nil : Double(r.filter { $0 }.count) / Double(r.count)
    }

    enum Span: String, CaseIterable { case day, week, month }
    struct Bin { var ok = 0; var fail = 0 }

    /// 叫醒趋势：day = 今天每小时，week = 最近 7 天每天，month = 最近 30 天每天（最后一格是今天 / 现在）
    func trend(_ span: Span) -> [Bin] {
        let cal = Calendar.current
        let today0 = cal.startOfDay(for: Date())
        var bins: [Bin]
        let index: (Double) -> Int?
        switch span {
        case .day:
            bins = Array(repeating: Bin(), count: 24)
            let s = today0.timeIntervalSince1970
            index = { $0 >= s ? cal.component(.hour, from: Date(timeIntervalSince1970: $0)) : nil }
        case .week, .month:
            let n = span == .week ? 7 : 30
            bins = Array(repeating: Bin(), count: n)
            index = { ts in
                let d = cal.dateComponents([.day], from: cal.startOfDay(for: Date(timeIntervalSince1970: ts)), to: today0).day ?? 99
                return d >= 0 && d < n ? n - 1 - d : nil
            }
        }
        for e in events {
            guard let ok = Self.wakeResult(e), let i = index(e.ts), i < bins.count else { continue }
            if ok { bins[i].ok += 1 } else { bins[i].fail += 1 }
        }
        return bins
    }

    /// 最近 n 次接通各用了几秒，早的在前
    func recentWaits(_ n: Int) -> [Double] {
        Array(events.filter(Self.isConnect).compactMap(\.value).prefix(n).reversed())
    }

    /// 最近 7 天每天的平均接通（没接通过的天跳过），早的在前
    func dailyAvg(days: Int = 7) -> [Double] {
        (0..<days).reversed().compactMap { stats(dayOffset: $0).avg }
    }

    /// 自动修复（src = grok / server）最近 days 天每天修好几次，早的在前、最后是今天
    func fixDaily(src: String, days: Int) -> [Int] {
        let cal = Calendar.current, today0 = cal.startOfDay(for: Date()).timeIntervalSince1970
        var out = [Int](repeating: 0, count: days)
        for e in events where e.src == src && (e.fixed ?? "").hasPrefix("已") {
            let back = Int(((today0 + 86400 - e.ts) / 86400).rounded(.up)) - 1
            if (0..<days).contains(back) { out[days - 1 - back] += 1 }
        }
        return out
    }
    func lastFix(src: String) -> Double? {
        events.filter { $0.src == src && ($0.fixed ?? "").hasPrefix("已") }.map(\.ts).max()
    }

    /// 最近 days 天每天的平均接通秒数（早的在前，最后一个是今天）；没接通过的天是 nil。只扫一遍事件
    func dailyAvgs(days: Int, device: String? = nil) -> [Double?] {
        let cal = Calendar.current, today0 = cal.startOfDay(for: Date()).timeIntervalSince1970
        var sum = [Double](repeating: 0, count: days), cnt = [Int](repeating: 0, count: days)
        for e in events where Self.isConnect(e) && (device == nil || e.src == device) {
            guard let v = e.value else { continue }
            let back = Int(((today0 + 86400 - e.ts) / 86400).rounded(.up)) - 1    // 0 = 今天
            guard (0..<days).contains(back) else { continue }
            sum[days - 1 - back] += v; cnt[days - 1 - back] += 1
        }
        return (0..<days).map { cnt[$0] > 0 ? sum[$0] / Double(cnt[$0]) : nil }
    }

    // MARK: 系统通知

    func start() {
        UNUserNotificationCenter.current().delegate = NotifyDelegate.shared
        if notify { askNotifyPermission() }
    }

    /// 系统设置里不让 Jarvis 发通知（设置页照这个提示）
    private(set) var notifyDenied = false

    private func askNotifyPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in
            Task { @MainActor in Monitor.shared.checkNotifyPermission() }
        }
    }

    func checkNotifyPermission() {
        Task { @MainActor in
            let s = await UNUserNotificationCenter.current().notificationSettings()
            notifyDenied = s.authorizationStatus == .denied
        }
    }

    func openNotificationSettings() {
        let id = Bundle.main.bundleIdentifier ?? "local.roundbot.gvb"
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)") { NSWorkspace.shared.open(url) }
    }

    private func post(_ title: String, _ body: String) {
        guard notify else { return }
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        c.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}

/// App 在前台时也弹；点通知打开窗口的「事件」页
final class NotifyDelegate: NSObject, UNUserNotificationCenterDelegate, @unchecked Sendable {
    static let shared = NotifyDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run {
            NSApp.activate()
            let wins = NSApp.windows.filter { $0.identifier?.rawValue.hasPrefix("main") == true }
            if wins.isEmpty {
                // 主窗口关着（开机自启时会关掉）：像点程序坞图标一样「重新打开」，SwiftUI 会把主窗口建回来
                NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: NSWorkspace.OpenConfiguration())
            }
            for w in wins { w.makeKeyAndOrderFront(nil) }
            PanelStore.shared.pickerShown = false
            go(.events)
        }
    }
}
