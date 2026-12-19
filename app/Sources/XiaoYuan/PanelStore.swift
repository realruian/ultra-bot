// 原生后台的数据：从服务器 http://127.0.0.1:8003 的接口拿状态（实时推送）、日志，发设置。
// 2026-11-30 起 App 窗口不再套网页，界面全部是 SwiftUI（见 DESIGN.md）。服务器接口没改。

import Foundation
import AVFoundation
import Observation

let panelBase = URL(string: "http://127.0.0.1:8003")!

/// 一台设备（服务器 devices 列表里的一项）
struct Dev: Identifiable, Equatable {
    let id: String
    let name: String
    let kind: String        // round / square / watch
    let faces: String       // grok = 能在 App 里试播表情
    let online: Bool
    let mode: String
    let emotion: String
    let updatedAt: Double
    let idleSince: Double
    let lastSeen: Double
    let checkin: Double     // 最近一次来查更新 / 取 bot 名单（设备待机时不连 WebSocket，online 是假的，靠它看「连着 Mac」）
    let info: [String: String]
    /// 连着 Mac：正在通话，或 2.5 分钟内来过（待机时每分钟来取一次名单）
    var reachable: Bool { online || Date().timeIntervalSince1970 - checkin < 150 }
    /// 最后一次和 Mac 有联系（连 WebSocket 或来取名单）。待机的手表 last_seen 不动、checkin 每分钟更新
    var lastContact: Double { max(lastSeen, checkin) }
    /// 自测脚本（core/tools/selftest）冒充的设备：App 里不显示（12-06：列表里多出「设备 00:09 · 从未连接」）
    var isTestDevice: Bool { info["model"] == "selftest" }

    init(_ d: [String: Any]) {
        id = d["id"] as? String ?? ""
        let label = d["name"] as? String ?? "设备"
        name = label.lowercased() == "superbot" ? "Ultra Bot Max" : label
        kind = d["kind"] as? String ?? "round"
        faces = d["faces"] as? String ?? ""
        online = d["online"] as? Bool ?? false
        mode = d["mode"] as? String ?? "idle"
        emotion = d["emotion"] as? String ?? "neutral"
        updatedAt = (d["updated_at"] as? NSNumber)?.doubleValue ?? 0
        idleSince = (d["idle_since"] as? NSNumber)?.doubleValue ?? 0
        lastSeen = (d["last_seen"] as? NSNumber)?.doubleValue ?? 0
        checkin = (d["checkin"] as? NSNumber)?.doubleValue ?? 0
        var inf: [String: String] = [:]
        for (k, v) in (d["info"] as? [String: Any]) ?? [:] { inf[k] = "\(v)" }
        info = inf
    }
}

/// 服务器推来的一份状态（只取 App 用得上的）
struct Snapshot {
    var pending: [DevicePermission] = []
    var trusted: [DevicePermission] = []
    var controlEnabled = false
    var recordAudio: Bool?
    var voiceprint: SeedVoiceprint?
    var serverTime = ""
    var now: Double = Date().timeIntervalSince1970
    var devices: [Dev] = []
    var provider = "seed"                           // 12-06 起专注 Seed：没拿到服务器状态前按 Seed 算（不先冒出 Grok 那几项提示）
    var speaker = ""                                  // Seed 现在用的音色 id（服务器 realtime.speaker）
    var speakers: [(id: String, name: String, desc: String)] = []   // 可选音色，按服务器 SPEAKERS 顺序（"vv（活泼女声）" 拆成名字和说明）
    var sessionsToday = 0
    var chatMark = ""                                 // 服务器内存里最新一句对话的 id + 条数：变了 = 有新对话，对话记录页去重取
    var mem = Mem()

    /// Seed 助手的人设与记忆（服务器 memoryStore.py；memory.json）。persona / style 空 = 用配置文件里的默认
    struct Mem: Equatable {
        var loaded = false
        var botName = "豆豆"
        var userName = ""
        var persona = ""
        var style = ""
        var defaultPersona = ""
        var defaultStyle = ""
        var notes: [Note] = []
        var used = 0
        var limit = 1480
        struct Note: Equatable, Identifiable { let id: String; let text: String }
        /// 现在实际用的（没自定义就是默认）
        var effPersona: String { persona.isEmpty ? defaultPersona : persona }
        var effStyle: String { style.isEmpty ? defaultStyle : style }
    }

    init() {}
    init(_ s: [String: Any]) {
        let access = s["access"] as? [String: Any]
        pending = (access?["pending"] as? [[String: Any]] ?? []).compactMap(DevicePermission.init)
        trusted = (access?["trusted"] as? [[String: Any]] ?? []).compactMap(DevicePermission.init)
        controlEnabled = s["codex_enabled"] as? Bool ?? true
        recordAudio = s["record_audio"] as? Bool
        voiceprint = SeedVoiceprint(s["voiceprint"] as? [String: Any])
        serverTime = s["server_time"] as? String ?? ""
        now = (s["now_ts"] as? NSNumber)?.doubleValue ?? Date().timeIntervalSince1970
        devices = ((s["devices"] as? [[String: Any]]) ?? []).map(Dev.init).filter { !$0.isTestDevice }
        let rt = (s["realtime"] as? [String: Any]) ?? [:]
        provider = (rt["provider"] as? String) ?? "seed"
        speaker = rt["speaker"] as? String ?? ""
        // 服务器的 dict 顺序就是 SPEAKERS 写的顺序（JSONSerialization 不保序，所以按 id 排一个固定顺序：女声在前）
        let order = ["zh_female_vv_jupiter_bigtts", "zh_female_xiaohe_jupiter_bigtts", "zh_male_yunzhou_jupiter_bigtts", "zh_male_xiaotian_jupiter_bigtts"]
        let sp = (rt["speakers"] as? [String: String]) ?? [:]
        speakers = sp.keys.sorted { (order.firstIndex(of: $0) ?? 99, $0) < (order.firstIndex(of: $1) ?? 99, $1) }.map { id in
            let label = sp[id] ?? id
            if let l = label.firstIndex(of: "（"), label.hasSuffix("）") {
                return (id, String(label[..<l]), String(label[label.index(after: l)..<label.index(before: label.endIndex)]))
            }
            return (id, label, "")
        }
        let today = ((s["stats"] as? [String: Any])?["today"] as? [String: Any]) ?? [:]
        sessionsToday = (today["sessions"] as? NSNumber)?.intValue ?? 0
        let chats = (s["chat_logs"] as? [[String: Any]]) ?? []
        chatMark = "\(chats.last?["id"] ?? "")/\(chats.count)"
        if let m = s["memory"] as? [String: Any] {
            mem.loaded = true
            mem.botName = (m["bot_name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "豆豆"
            mem.userName = m["user_name"] as? String ?? ""
            mem.persona = m["persona"] as? String ?? ""
            mem.style = m["style"] as? String ?? ""
            mem.defaultPersona = m["default_persona"] as? String ?? ""
            mem.defaultStyle = m["default_style"] as? String ?? ""
            mem.notes = ((m["notes"] as? [[String: Any]]) ?? []).map { Mem.Note(id: "\($0["id"] ?? "")", text: $0["text"] as? String ?? "") }
            mem.used = (m["used_chars"] as? NSNumber)?.intValue ?? 0
            mem.limit = (m["limit"] as? NSNumber)?.intValue ?? 1480
        }
    }
}

enum Page: String, CaseIterable { case overview, chats, events, logs, settings, device }   // 12-04：加对话记录   // 12-03：Bot 页并进对话设置

/// 对话记录里的一句（服务器 panelState.record_chat；chats/YYYY-MM-DD.jsonl）
struct ChatLine: Identifiable, Equatable {
    let id: String
    let ts: Double
    let user: Bool          // true = 我说的，false = 助手答的
    let text: String
    let tag: String         // 被打断 / 秒回 / 不是主人 / 录声纹
    let device: String
    let deviceName: String
    let session: String     // 一通的 id；12-04 之前的记录没有

    init(_ d: [String: Any], index: Int) {
        ts = (d["ts"] as? NSNumber)?.doubleValue ?? 0
        id = "\(index)-\(ts)"
        user = (d["role"] as? String) == "user"
        text = d["text"] as? String ?? ""
        tag = d["tag"] as? String ?? ""
        device = d["device"] as? String ?? ""
        deviceName = d["device_name"] as? String ?? ""
        session = d["session"] as? String ?? ""
    }
}

/// 一通对话：同一个 session；没有 session 的老记录按「同一台设备、隔不到 3 分钟」算一通
struct ChatCall: Identifiable {
    let id: String
    let device: String
    let deviceName: String
    var lines: [ChatLine]
    var start: Double { lines.first?.ts ?? 0 }
    var end: Double { lines.last?.ts ?? 0 }

    static func group(_ lines: [ChatLine]) -> [ChatCall] {
        var out: [ChatCall] = []
        for l in lines.sorted(by: { $0.ts < $1.ts }) {
            if var last = out.last, last.device == l.device,
               l.session.isEmpty ? (last.lines.last?.session.isEmpty == true && l.ts - last.end < 180) : last.lines.last?.session == l.session {
                last.lines.append(l)
                out[out.count - 1] = last
            } else {
                out.append(ChatCall(id: l.id, device: l.device, deviceName: l.deviceName, lines: [l]))
            }
        }
        return out
    }
}

/// bot 名单页里的一个 bot（服务器 /api/panel/bots）。key = Grok Bot 里的 id；color = 头像颜色 0xRRGGBB
struct BotItem: Identifiable, Equatable {
    let key: String
    let name: String
    let color: UInt32
    var id: String { key }
    init(key: String, name: String, color: UInt32) { self.key = key; self.name = name; self.color = color }
    /// 服务器没给颜色时用的灰：和服务器 botList.NO_COLOR、设备上的球是同一个值（Grok Bot 色板里的灰，不是界面主题色）
    static let noColor: UInt32 = 0x777777
    init(_ d: [String: Any]) {
        key = d["key"] as? String ?? ""
        name = d["name"] as? String ?? ""
        color = (d["color"] as? NSNumber)?.uint32Value ?? Self.noColor
    }
}

/// 名单接口回的不是 200 / 不是 JSON 对象
private struct BotReplyError: Error { let code: Int }

@MainActor
@Observable
final class PanelStore {
    static let shared = PanelStore()

    // 状态
    private(set) var snap = Snapshot()
    var dialog: String? = nil             // 对话设置开着的弹窗：name / user / persona / style / notes / bots
    var snapshotProvider: String? = nil   // snapshot 命令 settings@grokcall / settings@seed 用
    var serverOk: Bool? = nil          // nil = 还在连
    var page: Page = .overview
    var search = ""
    var hover: String? = nil                        // 鼠标停在哪个控件上（没有 @State，统一放这里）
    var trendSpan: Monitor.Span = .day      // 总览「叫醒趋势」看哪段
    var trendHover: Int? = nil              // 鼠标停在第几格
    var overviewWidth: CGFloat = 1000        // 总览内容宽，决定排几列
    var bottomInset: CGFloat = 0             // 底部问题条占了多高（MainView 量），页面底部让出这么多
    var introShown = false                   // 总览首次入场动画放过没有（这次运行只放一次）
    var appearance: Appearance = .current   // 外观（设置页）

    // 设备选择（和网页版同一个规则：记住上次选的；没有就挑在线的，再没有就第一台）
    private(set) var curDevId: String? = UserDefaults.standard.string(forKey: "jarvis.device")
    var pickerShown = false
    var pickId: String? = nil
    var showPickerOnLaunch: Bool {
        get { _ = pickerPrefTick; return UserDefaults.standard.object(forKey: "jarvis.showPicker") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "jarvis.showPicker"); pickerPrefTick += 1 }
    }
    private var pickerPrefTick = 0
    var menuOpen = false

    // 对话记录页（12-04）：看哪天（nil = 今天）、哪台设备。默认跟左下角选中的设备走；页面上另选了设备 / 全部设备就按那个，
    // 左下角换设备时又回到跟着走（用户：对话记录要跟着设备走）
    var chatDay: String? = nil
    var chatPick: String? = nil
    var chatAll = false
    var chatDevice: String? { chatAll ? nil : (chatPick ?? curDev?.id) }
    private(set) var chatLines: [ChatLine] = []
    private(set) var chatDays: [(date: String, count: Int)] = []
    private(set) var chatLoaded = false
    private(set) var chatError: String? = nil
    private var chatSeenMark = ""

    // 事件页筛选
    var eventFilter = "all"
    var eventDevice: String? = nil

    // bot 名单（设备上能切换到哪些 bot）。只存在服务器上。botSelected / botOthers 是页面上正在调的草稿：
    // 开关、拖动只改草稿，点「保存」才整份发给服务器，设备随后才更新（12-01 用户：会反复试，不要每动一下就同步到设备）
    private(set) var botMain = "Jarvis"
    private(set) var botSelected: [BotItem] = []
    private(set) var botOthers: [BotItem] = []
    private(set) var botMax = 7
    private(set) var botsLoaded = false
    private(set) var botsError: String? = nil   // 读名单失败的原因（页面上照着写），nil = 没失败
    private(set) var botRosterOk = true         // 读不到 Grok Bot 里的 bot（没装 / 没登录）
    var botDropTarget: String? = nil            // 正拖到哪一行上
    // 服务器上现在存着的那一份。「还原」直接用它，不用再去问服务器（12-01 审查：原来还原靠重新请求，服务器不通时点了没反应）
    private var botServerSelected: [BotItem] = []
    private var botServerOthers: [BotItem] = []
    private(set) var botSaving = false
    private(set) var botSaveError: String? = nil    // 没存上的原因，nil = 没失败
    private(set) var botJustSaved = false           // 刚存上：「保存」旁边亮 2 秒「已保存」（12-03 用户：点了保存要有提示）
    private var botSavedToken = 0
    private var botDraftRev = 0     // 草稿每改一次 +1。请求回来时发现它变过，就不拿服务器的结果盖草稿（12-01 审查）
    private var botLoading = false
    private var botLoadSeq = 0
    private var botRetryAt = Date.distantPast   // 读失败后，最早什么时候再自动试一次
    var botsDirty: Bool { botSelected.map(\.key) != botServerSelected.map(\.key) }
    // 首次引导（12-03，OnboardingView）：主 bot 能从 Grok Bot 全部 bot 里点选
    private(set) var botAll: [BotItem] = []
    private(set) var botMainFound = false
    private(set) var botMainKey: String? = nil
    var botMainSaving = false
    var botMainError: String? = nil
    var onboarding = false                // 主窗口现在显示引导页
    var onboardDecided = false            // 这次启动已经决定过要不要显示
    var obStep = 0
    var obTarget: String?
    var obTrial: TrialProgress = .ready
    var obSawCall = false
    var obGrokActive = false
    var obMicOk: Bool?
    var obAudioCapture = 2
    var obFirewall: SetupCheck.Firewall = .unknown
    var obLAN = false
    var obGrokItems: [ObItem] = []
    var obFromExtras = false
    var obSwitching = false
    var obHelp = false
    var obPreview = false
    var obCallError: String? = nil        // 试通话没接通的原因（接线桥 error 事件）
    var obStepAt = Date()                 // 进当前这一步的时间（Seed 试通话只认这之后说的话）


    // 日志
    var logLevel = "all"
    var logAuto = true
    private(set) var logLines: [String] = []
    private(set) var logError = false
    private(set) var logLoaded = false
    private(set) var logVersion = 0
    var logAtBottom = true                  // 日志框现在是不是滚在最底（LogBox 报上来）
    private(set) var logFollow = true       // 这次新日志到的时候在不在最底：在才跟着滚，往上翻着看时不打断
    private var logTimer: Timer?

    private var eventsTask: Task<Void, Never>?
    private var started = false
    private var connected = false

    private init() {}

    // MARK: 设备

    var devices: [Dev] { snap.devices }
    var curDev: Dev? {
        devices.first { $0.id == curDevId } ?? devices.first { $0.online } ?? devices.first
    }

    /// 只给离屏渲染用：换当前设备但不存下来
    func previewDevice(_ id: String) { curDevId = id }

    func selectDevice(_ id: String) {
        curDevId = id
        chatPick = nil; chatAll = false
        UserDefaults.standard.set(id, forKey: "jarvis.device")
        menuOpen = false
        pickerShown = false
    }

    func openPicker() {
        menuOpen = false
        pickId = curDev?.id
        pickerShown = true
    }

    /// 设备一句话状态。待机的手表不连 WebSocket（online 是假），但每分钟来取名单（reachable）：算「待机」，不算离线
    /// （12-03 审查：原来 StopWatch 好好连着却显示「离线 · 30 分钟前」）
    func devStatus(_ d: Dev?) -> String {
        guard let d else { return "—" }
        if d.online { return Fmt.mode[d.mode] ?? "在线" }
        if d.reachable { return "待机" }
        return d.lastContact > 0 ? "离线 · \(Fmt.ago(snap.now - d.lastContact))" : "离线"
    }

    // MARK: 连接

    /// 主窗口第一次出现时：按设置弹「选择设备」，顺便确保连上
    func start() {
        guard !started else { return }
        started = true
        if showPickerOnLaunch { pickerShown = true }
        startConnection()
    }

    /// 连服务器的实时推送。App 一启动就调（AppModel.start）：开机自启不开窗口时，监控（叫醒、没接通、离线提醒）也要工作
    /// （原来只在窗口出现时才连，没开过窗口就什么都不记）
    func startConnection() {
        guard !connected else { return }
        connected = true
        connect()
    }

    /// ⌘R：重新连一次、重新拉日志
    func reload() {
        eventsTask?.cancel()
        serverOk = nil   // 左下角先显示「正在连接…」，看得出执行了
        connect()
        if page == .logs { Task { await loadLogs() } }
        if page == .settings { Task { await loadBots() } }
    }

    private func connect() {
        eventsTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    var req = URLRequest(url: panelBase.appending(path: "api/panel/events"))
                    req.timeoutInterval = 10   // 服务器每秒推一次；10 秒没东西 = 卡住了，重连（原来 3600，卡死时最长一小时显示旧数据）
                    let (bytes, resp) = try await URLSession.shared.bytes(for: req)
                    guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data:") else { continue }
                        let json = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
                        if let obj = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] {
                            self?.apply(obj)
                        }
                    }
                    throw URLError(.networkConnectionLost)
                } catch {
                    if Task.isCancelled { return }
                    self?.serverOk = false
                    try? await Task.sleep(for: .seconds(1.5))
                }
            }
        }
    }

    // Seed 助手（对话设置页）：和 Bot 页一样先改草稿，点「保存」才发给服务器
    var pName = ""
    var pUser = ""
    var pPersona = ""
    var pStyle = ""
    private var pServer = Snapshot.Mem()       // 草稿是从哪一份服务器数据来的
    private var pInited = false
    static let personaMax = 600, styleMax = 700, nameMax = 12   // 和服务器 memoryStore 一样
    var personaDirty: Bool {
        pInited && (pName != pServer.botName || pUser != pServer.userName || pPersona != pServer.effPersona || pStyle != pServer.effStyle)   // 还没读到服务器数据时不算改过（原来服务器没开也亮「未保存」点）
    }
    var personaInvalid: Bool {
        pName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pPersona.count > Self.personaMax || pStyle.count > Self.styleMax
    }

    private func syncPersona(_ m: Snapshot.Mem) {
        guard m.loaded else { return }
        if !pInited || !personaDirty {
            pName = m.botName; pUser = m.userName; pPersona = m.effPersona; pStyle = m.effStyle
            pInited = true
        }
        pServer = m
    }

    func revertPersona() {
        pName = pServer.botName; pUser = pServer.userName; pPersona = pServer.effPersona; pStyle = pServer.effStyle
        Ops.shared.clear("persona")
    }
    /// 人设 / 说话风格恢复成默认（还要点「保存」）
    func defaultPersona() { pPersona = pServer.defaultPersona }
    func defaultStyle() { pStyle = pServer.defaultStyle }

    /// 打开对话设置的弹窗：草稿先回到服务器那一份（上次取消没丢干净的不带进来）
    func openDialog(_ k: String) {
        if k == "bots" { revertBots() } else if k == "voice" { pVoice = snap.speaker; Ops.shared.clear("voice") } else { revertPersona() }
        dialog = k
    }

    /// 取消 / Esc：丢掉弹窗里的改动再关
    func closeDialog(_ k: String) {
        if k == "bots" { revertBots() } else if k == "voice" { pVoice = snap.speaker; stopPreview() } else if k != "notes" { revertPersona() }
        dialog = nil
    }

    func savePersona(then: (() -> Void)? = nil) {
        let m = pServer
        let name = pName.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = pPersona.trimmingCharacters(in: .whitespacesAndNewlines), st = pStyle.trimmingCharacters(in: .whitespacesAndNewlines)
        // 和默认一样就存空：以后改了配置文件里的默认，这边跟着变
        let body: [String: Any] = [
            "action": "set_persona", "bot_name": name, "user_name": pUser.trimmingCharacters(in: .whitespacesAndNewlines),
            "persona": p == m.defaultPersona.trimmingCharacters(in: .whitespacesAndNewlines) ? "" : p,
            "style": st == m.defaultStyle.trimmingCharacters(in: .whitespacesAndNewlines) ? "" : st,
        ]
        Ops.shared.run("persona", running: "正在保存…", done: "已保存") { [weak self] in
            _ = try await Net.post("api/panel/action", body)
            // 存上了：草稿就是服务器那一份，等下一次推送前先别算成「未保存」
            guard let self else { return }
            var n = self.pServer
            n.botName = name; n.userName = body["user_name"] as? String ?? ""
            n.persona = body["persona"] as? String ?? ""; n.style = body["style"] as? String ?? ""
            self.pServer = n
            self.pName = n.botName; self.pUser = n.userName; self.pPersona = n.effPersona; self.pStyle = n.effStyle
            then?()
        }
    }

    // 声音（12-03）：弹窗里先选，点「保存」才发 set_realtime speaker，下一通生效。试听 = 服务器用 Seed 现合成一句（有缓存）
    var pVoice = ""
    var voiceDirty: Bool { !pVoice.isEmpty && pVoice != snap.speaker }
    private(set) var previewing: String? = nil      // 正在取 / 正在放哪个音色的试听
    private(set) var previewError: String? = nil
    private var player: AVAudioPlayer? = nil

    func voiceName(_ id: String) -> String {
        snap.speakers.first { $0.id == id }.map { $0.name } ?? (id.isEmpty ? "—" : id)
    }

    func saveVoice(then: (() -> Void)? = nil) {
        let v = pVoice
        Ops.shared.run("voice", running: "正在保存…", done: "已保存") { [weak self] in
            _ = try await Net.post("api/panel/action", ["action": "set_realtime", "speaker": v])
            self?.snap.speaker = v   // 等下一次推送前先别算成「未保存」
            then?()
        }
    }

    func playPreview(_ id: String) {
        player?.stop()
        previewError = nil
        if previewing == id { previewing = nil; return }   // 再点一次 = 停
        previewing = id
        Task { [weak self] in
            do {
                var req = URLRequest(url: panelBase.appending(path: "api/panel/voice_preview")
                    .appending(queryItems: [URLQueryItem(name: "speaker", value: id)]))
                req.timeoutInterval = 20   // 第一次要现合成
                let (data, resp) = try await URLSession.shared.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard code == 200 else { throw OpFailure(msg: "服务器出错（\(code)）") }
                guard let self, self.previewing == id else { return }
                let p = try AVAudioPlayer(data: data)
                self.player = p
                p.play()
                try? await Task.sleep(for: .seconds(p.duration + 0.1))
                if self.previewing == id && self.player === p { self.previewing = nil }
            } catch {
                guard let self, self.previewing == id else { return }
                self.previewing = nil
                self.previewError = "无法试听：\(Net.reason(error))"
            }
        }
    }

    func stopPreview() { player?.stop(); previewing = nil; previewError = nil }

    func deleteNote(_ id: String) {
        Ops.shared.run("note-\(id)", running: "正在删除…", done: "已删除") {
            _ = try await Net.post("api/panel/action", ["action": "delete_memory", "id": id])
        }
    }

    private func apply(_ obj: [String: Any]) {
        snap = Snapshot(obj)
        if onboarding, obStep == Onboarding.Step.call.rawValue, snap.provider == "grokcall",
           let id = obTarget, snap.devices.contains(where: { $0.id == id && $0.online }) {
            obGrokActive = true
        }
        if onboarding, obStep == Onboarding.Step.call.rawValue, snap.provider == "seed",
           let id = obTarget, let lines = obj["chat_logs"] as? [[String: Any]] {
            obTrial = max(obTrial, .seed(lines, device: id, since: obStepAt.timeIntervalSince1970))
        }
        if let f = snapshotProvider { snap.provider = f }   // 只给 snapshot 命令用：画另一种模型下的对话设置
        syncPersona(snap.mem)
        serverOk = true
        if pickerShown && pickId == nil { pickId = curDev?.id }
        Monitor.shared.devicesChanged(snap.devices, provider: snap.provider)
        // 服务器的状态推过来了 = 它在运行。Bot 页上次没读到名单（比如刚好在服务器重启的那几秒点进来）就再读一次，
        // 不然页面会一直停在「读不到 bot 名单」（12-01 审查）。每 3 秒最多试一次
        if page == .chats, chatDay == nil, snap.chatMark != chatSeenMark { Task { await loadChats() } }   // 今天有新对话：跟着更新
        if page == .settings, snap.provider != "seed", botsError != nil || !botsLoaded, Date() >= botRetryAt { Task { await loadBots() } }
    }

    /// 对话设置「模型」：发给服务器，看回应（OpStatus "provider" 显示正在保存 / 已保存 / 原因）
    func setProvider(_ p: String) {
        guard p != snap.provider else { return }
        Ops.shared.run("provider", running: "正在保存…", done: "已保存") {
            try await Net.post("api/panel/action", ["action": "set_realtime", "provider": p])
        }
    }

    // MARK: bot 名单

    /// keepDraft = 页面上有没保存的改动（或者等回应的时候又改了）：只更新「服务器上那一份」，草稿不动
    private func applyBots(_ obj: [String: Any], keepDraft: Bool) {
        botMain = ((obj["main"] as? [String: Any])?["name"] as? String) ?? "Jarvis"
        botMax = (obj["max"] as? NSNumber)?.intValue ?? 7
        botServerSelected = ((obj["selected"] as? [[String: Any]]) ?? []).map(BotItem.init)
        botServerOthers = ((obj["others"] as? [[String: Any]]) ?? []).map(BotItem.init)
        botRosterOk = obj["roster_ok"] as? Bool ?? true
        botAll = ((obj["all"] as? [[String: Any]]) ?? []).map(BotItem.init)
        botMainFound = obj["main_found"] as? Bool ?? false
        botMainKey = obj["main_key"] as? String
        botsLoaded = true
        botsError = nil
        if !keepDraft {
            botSelected = botServerSelected
            botOthers = botServerOthers
        }
    }

    /// 引导页：把主 bot 换成 Grok Bot 里的这个（POST {"main": key}）
    func setMainBot(_ key: String) {
        guard !botMainSaving else { return }
        botMainSaving = true
        botMainError = nil
        Task {
            defer { botMainSaving = false }
            do {
                var req = URLRequest(url: panelBase.appending(path: "api/panel/bots"))
                req.httpMethod = "POST"
                req.timeoutInterval = 5
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: ["main": key])
                let (data, resp) = try await URLSession.shared.data(for: req)
                applyBots(try Self.botReply(data, resp), keepDraft: botsDirty)
            } catch {
                botMainError = Self.botFailure(error)
            }
        }
    }

    private static func botReply(_ data: Data, _ resp: URLResponse) throws -> [String: Any] {
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw BotReplyError(code: code) }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw BotReplyError(code: 200) }
        return obj
    }

    /// 失败原因写成一句话（原来不管什么原因都写「服务器没有运行」，超时、404、500 也是这句）
    private static func botFailure(_ error: Error) -> String {
        if let e = error as? BotReplyError { return e.code == 200 ? "服务器响应异常" : "服务器出错（\(e.code)）" }
        if (error as? URLError)?.code == .timedOut { return "服务器无响应" }
        return "服务器未运行"
    }

    func loadBots() async {
        guard !botLoading else { return }
        botLoading = true
        defer { botLoading = false }
        let rev = botDraftRev, wasDirty = botsDirty
        botLoadSeq += 1
        let seq = botLoadSeq
        do {
            var req = URLRequest(url: panelBase.appending(path: "api/panel/bots"))
            req.timeoutInterval = 5
            let (data, resp) = try await URLSession.shared.data(for: req)
            let obj = try Self.botReply(data, resp)
            guard seq == botLoadSeq else { return }   // 发出后又保存过：这份是保存前的旧名单，别盖掉（不然「已保存」又变回「未保存」）
            applyBots(obj, keepDraft: wasDirty || botDraftRev != rev)
        } catch {
            botsError = Self.botFailure(error)
            botRetryAt = Date().addingTimeInterval(3)
        }
    }

    /// 「保存」：整份草稿按顺序发给服务器；回来的是服务器认的结果，以它为准。设备下一次来取（最长 1 分钟）就更新。
    /// 失败时草稿留着不动，可以再点一次
    func saveBots(then: (() -> Void)? = nil) {
        guard botsDirty, !botSaving else { return }
        let keys = botSelected.map(\.key)
        let rev = botDraftRev
        botSaving = true
        botSaveError = nil
        Task {
            defer { botSaving = false }
            do {
                var req = URLRequest(url: panelBase.appending(path: "api/panel/bots"))
                req.httpMethod = "POST"
                req.timeoutInterval = 5
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject: ["keys": keys])
                let (data, resp) = try await URLSession.shared.data(for: req)
                let obj = try Self.botReply(data, resp)
                // 等回应的时候又动了开关 / 顺序：那几下留在页面上（还是「未保存」），不被这次的结果盖掉
                botLoadSeq += 1   // 保存前发出、还没回来的读名单作废
                applyBots(obj, keepDraft: botDraftRev != rev)
                flashSaved()
                then?()
            } catch {
                botSaveError = Self.botFailure(error)
            }
        }
    }

    /// 「已保存」亮 2 秒。单独一个 Task：不拖住 botSaving（保存按钮马上能再点）；连点几次以最后一次为准
    private func flashSaved() {
        botSavedToken += 1
        let token = botSavedToken
        botJustSaved = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            if botSavedToken == token { botJustSaved = false }
        }
    }

    /// 「还原」：丢掉草稿，回到服务器上存着的那份。用本地留的那一份马上恢复，再顺便向服务器要一次最新的
    func revertBots() {
        botSelected = botServerSelected
        botOthers = botServerOthers
        botDraftRev += 1
        botSaveError = nil
        botJustSaved = false
        Task { await loadBots() }
    }

    var botsFull: Bool { botSelected.count >= botMax }

    /// 开 = 加到名单末尾；关 = 拿掉，回到下面那组。只改草稿，点「保存」才生效
    func setBot(_ key: String, on: Bool) {
        if on {
            guard !botsFull, let i = botOthers.firstIndex(where: { $0.key == key }) else { return }
            botSelected.append(botOthers.remove(at: i))
        } else {
            guard let i = botSelected.firstIndex(where: { $0.key == key }) else { return }
            botOthers.insert(botSelected.remove(at: i), at: 0)
        }
        botDraftRev += 1
        botSaveError = nil
        botJustSaved = false
    }

    /// 把一个 bot 挪到另一个 bot 现在的位置（拖动 / 右键菜单）
    func moveBot(_ key: String, to index: Int) {
        guard let from = botSelected.firstIndex(where: { $0.key == key }) else { return }
        let to = max(0, min(botSelected.count - 1, index))
        guard to != from else { return }
        let item = botSelected.remove(at: from)
        botSelected.insert(item, at: to)
        botDraftRev += 1
        botSaveError = nil
        botJustSaved = false
    }

    func moveBot(_ key: String, onto target: String) {
        guard let to = botSelected.firstIndex(where: { $0.key == target }) else { return }
        moveBot(key, to: to)
    }

    // MARK: 对话记录

    static let dayKey: DateFormatter = { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f }()

    func setChatDay(_ d: String?) { chatDay = d; chatLines = []; chatLoaded = false; Task { await loadChats() } }

    /// 取一天的对话。失败写在页面上（chatError），不弹窗
    func loadChats() async {
        let day = chatDay ?? Self.dayKey.string(from: Date())
        chatSeenMark = snap.chatMark
        var c = URLComponents(url: panelBase.appending(path: "api/panel/chats"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "date", value: day)]
        do {
            var req = URLRequest(url: c.url!)
            req.timeoutInterval = 5
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { throw OpFailure(msg: "服务器出错（\(code)）") }
            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw OpFailure(msg: "服务器响应异常") }
            guard day == (chatDay ?? Self.dayKey.string(from: Date())) else { return }   // 等回应时换了日子
            chatLines = ((obj["items"] as? [[String: Any]]) ?? []).enumerated().map { ChatLine($0.element, index: $0.offset) }
            chatDays = ((obj["days"] as? [[String: Any]]) ?? []).map { ($0["date"] as? String ?? "", ($0["count"] as? NSNumber)?.intValue ?? 0) }
            chatError = nil
            chatLoaded = true
        } catch {
            chatError = "无法读取对话记录：\(Net.reason(error))"
            chatLoaded = true
        }
    }

    // MARK: 日志

    func pageChanged() {
        logTimer?.invalidate(); logTimer = nil
        if page == .chats { Task { await loadChats() } }
        if page == .settings { Task { await loadBots() } }   // 有没保存的草稿时只更新「服务器上那一份」，草稿不动（见 applyBots）
        guard page == .logs else { return }
        Task { await loadLogs() }
        if logAuto {
            logTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
                Task { @MainActor in await PanelStore.shared.loadLogs() }
            }
        }
    }

    func setLogLevel(_ l: String) { logLevel = l; Task { await loadLogs() } }
    func setLogAuto(_ on: Bool) { logAuto = on; pageChanged() }

    /// 自动刷新用：失败只在日志框里写「读不到」
    func loadLogs() async { try? await fetchLogs() }

    /// 「刷新」按钮：正在刷新 → ✓ 已刷新 / 原因（原来点了看不出有没有执行）
    func refreshLogs() {
        Ops.shared.run("logs", running: "正在刷新…", done: "已刷新") { try await self.fetchLogs() }
    }

    private func fetchLogs() async throws {
        let level = logLevel
        var c = URLComponents(url: panelBase.appending(path: "api/panel/logs"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "lines", value: "400"), URLQueryItem(name: "level", value: level)]
        do {
            var req = URLRequest(url: c.url!)
            req.timeoutInterval = 5
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { throw OpFailure(msg: "服务器出错（\(code)）") }
            guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw OpFailure(msg: "服务器响应异常") }
            guard level == logLevel else { return }   // 等回应时换了级别：这份是旧级别的，别盖掉新的
            let lines = obj["lines"] as? [String] ?? []
            if lines != logLines { logFollow = logAtBottom; logLines = lines; logVersion += 1 }
            logError = false
            logLoaded = true
        } catch {
            if level == logLevel { logError = true }
            throw error
        }
    }

    /// 窗口关了：停掉日志的自动刷新（App 常驻后台，原来会一直每 3 秒拉一次）
    func windowClosed() {
        logTimer?.invalidate(); logTimer = nil
    }
}

/// 文案和格式（照抄网页版）
enum Fmt {
    static let mode = ["idle": "待机", "connecting": "正在连接…", "listening": "聆听中", "thinking": "思考中", "speaking": "说话中"]
    static let providers: [(String, String)] = [("seed", "Seed-Realtime 1.0"), ("grokcall", "Grok Bot")]   // 12-03 删了 O2.0
    static let providerDesc = [
        "seed": "Codex 办事 · 0.2 元/分钟",
        "grokcall": "需要同时打开 Grok Bot",
    ]

    static func ago(_ sec: Double) -> String {
        if sec < 60 { return "刚刚" }
        if sec < 3600 { return "\(Int((sec / 60).rounded())) 分钟前" }
        if sec < 86400 { return "\(Int((sec / 3600).rounded())) 小时前" }
        return "\(Int((sec / 86400).rounded())) 天前"
    }

    static func clock(_ ts: Double) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss"
        return f.string(from: Date(timeIntervalSince1970: ts))
    }

    /// 「12:03:04（5 分钟前）」
    static func when(_ ts: Double?, now: Double) -> String {
        guard let ts, ts > 0 else { return "—" }
        return "\(clock(ts))（\(ago(now - ts))）"
    }
}

extension PanelStore {
    /// 离屏截图只使用虚拟设备；不连接真实服务器、不写用户的设置进度。
    func previewSetup(_ code: String) {
        obPreview = true
        obStep = Int(code.prefix(1)) ?? 0
        serverOk = !code.contains("offline")
        obLAN = serverOk == true
        obHelp = code.hasSuffix("x")
        if code == "2" { obGrokItems = Onboarding.grokItems }
        if code == "1blocked" { obFirewall = .blocked }
        let id = "02:00:00:00:00:07"
        if code == "8pending", let p = DevicePermission(["id": "example", "device": id]) { snap.pending = [p] }
        if obStep == 5 || code == "8ok" {
            snap.devices = [Dev(["id": id, "name": "Ultra Bot Max", "checkin": Date().timeIntervalSince1970])]
            obTarget = id
        }
        if code == "5ok" { obTrial = .replied }
    }
}
