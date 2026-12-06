// 本机桥：服务器（grokCall.py）连上来，这里负责开始/挂断Jarvis通话、双向转声音。
//
// 协议（TCP 127.0.0.1，一次一个客户端，新连接顶掉旧的）：每帧 = 1 字节类型 + 4 字节长度（大端）+ 内容
//   服务器 → 桥：'S' 开始通话 {"bot": "Jarvis"}；'A' Jarvis 的声音 16k 单声道 s16le；'H' 挂断
//   桥 → 服务器：'A' Grok Bot 的声音 24k 单声道 s16le；'E' 事件 JSON
//       call_started / call_ended（reason: hangup|dropped）/ error（msg）

import AppKit
import AVFoundation
import Foundation

public let grokBundleID = "com.anysphere.sand"
public let blackHoleName = "BlackHole"

public enum BridgeState: Equatable, Sendable {
    case starting
    case waitingForServer          // 桥开着，服务器还没连上（Jarvis 没被叫醒时服务器也会连着，见下）
    case idle                      // 服务器连着，没在通话
    case inCall(bot: String)
    case problem(String)
}

public final class Bridge: @unchecked Sendable {
    public let port: UInt16
    /// 状态变化时回调（在后台线程上，调用方自己切回主线程）
    public var onState: ((BridgeState) -> Void)?
    public var onLog: ((String) -> Void)?
    /// 发给服务器的事件也给 App 一份（call_started / call_ended / error），App 记进「事件」页。
    /// 另有两个只给 App 的：busy（通话中又来一台设备，回了占线）、false_drop（报了对方挂断后发现通话还开着）
    public var onEvent: (([String: Any]) -> Void)?

    private var client: Int32 = -1
    private let sendLock = NSLock()
    private let ctl = DispatchQueue(label: "xiaoyuan.bridge.ctl")   // 点按钮、开关 tap 串行做
    private var player: DevicePlayer?
    private let inFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private let outFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 24000, channels: 1, interleaved: true)!
    private var tap: AppTap?
    private var converter: AVAudioConverter?
    private var currentBot: String?
    private var lastStartedBot: String?  // 上次打给谁：同一个 bot 不用等聊天页切换
    private var watchTimer: DispatchSourceTimer?
    private var recheckTimer: DispatchSourceTimer?   // 报了对方挂断之后的复查（startRecheck）
    private var missedHangup = 0
    private var sawHangup = false      // 这次通话里看到过「Hang up」按钮没有
    private var blindChecks = 0        // 接通后一直没看到「Hang up」的次数
    private var micChecked = false     // 这通已经确认过 Grok Bot 用的麦克风
    private var micCheckTries = 0
    private var cleanupTimer: DispatchSourceTimer?
    private var flagsTimer: DispatchSourceTimer?     // 每分钟看 Grok Bot 是不是带着「被挡住也照常刷新」参数在跑   // 挂断没成功（多半是锁屏）时，隔几秒再试
    private var lastTapAt = Date()     // 上次从 Grok Bot 截到声音数据的时间（没人说话时也一直有数据，只是静音）
    private let link = NSCondition()   // 保护 serving / dialing
    private var serving = false        // 有一个连接的线程在跑（含断开后的挂断收尾）
    private var dialing = false        // 正在拨号（startCall 进行中）
    private var closing = false        // 这个连接已经在挂断 / 已断开，正在收尾

    public init(port: UInt16 = 47800) { self.port = port }

    private func setState(_ s: BridgeState) { onState?(s) }

    private func log(_ msg: String) {
        let ts = ISO8601DateFormatter().string(from: Date())
        let line = "[\(ts)] \(msg)"
        FileHandle.standardError.write((line + "\n").data(using: .utf8)!)
        Bridge.appendToFile(line)
        onLog?(line)
    }

    /// 桥的日志也写一份到 ~/Library/Logs/jarvis-bridge.log（2026-11-30：误报挂断那次没日志可查）。超过 2MB 就清空重来
    private static let logURL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/jarvis-bridge.log")
    private static func appendToFile(_ line: String) {
        let fm = FileManager.default
        let path = logURL.path
        if let size = (try? fm.attributesOfItem(atPath: path))?[.size] as? Int, size > 2_000_000 {
            try? fm.removeItem(atPath: path)
        }
        if !fm.fileExists(atPath: path) { fm.createFile(atPath: path, contents: nil) }
        guard let h = try? FileHandle(forWritingTo: logURL) else { return }
        defer { try? h.close() }
        _ = try? h.seekToEnd()
        try? h.write(contentsOf: Data((line + "\n").utf8))
    }

    /// 在后台线程跑；主线程要空着（放音引擎要用）
    public func start() {
        Thread { [self] in self.run() }.start()
    }

    private func run() {
        setState(.starting)
        // 打不开 BlackHole / 端口被占：每 5 秒再试，好了自己接上。
        // 2026-11-30 审查：原来失败就直接退出这个线程，之后装好 BlackHole、给了权限、关掉旧的 GVB 都没用，只能重启 App
        var lastProblem = ""
        func retryLater(_ msg: String) {
            if msg != lastProblem { log(msg + "，每 5 秒重试"); lastProblem = msg }
            setState(.problem(msg))
            Thread.sleep(forTimeInterval: 5)
        }
        while player == nil {
            do {
                let p = try DevicePlayer(deviceName: blackHoleName, format: inFormat)
                p.onRestart = { [weak self] msg in self?.log(msg) }
                p.onDrop = { [weak self] q in self?.log(String(format: "手表的声音积压了 %.2f 秒（WiFi 卡过？），丢掉新来的，免得越来越慢", q)) }
                player = p
            } catch {
                retryLater("打不开 BlackHole：\(error.localizedDescription)")
            }
        }

        var srv: Int32 = -1
        while srv < 0 {
            let s = socket(AF_INET, SOCK_STREAM, 0)
            var yes: Int32 = 1
            setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
            var sa = sockaddr_in()
            sa.sin_family = sa_family_t(AF_INET)
            sa.sin_port = port.bigEndian
            sa.sin_addr.s_addr = inet_addr("127.0.0.1")
            let ok = withUnsafePointer(to: &sa) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
            if ok == 0, listen(s, 1) == 0 {
                srv = s
            } else {
                if s >= 0 { close(s) }
                retryLater("端口 \(port) 被占用（是不是旧的 GVB 还开着）")
            }
        }
        log("桥已启动：127.0.0.1:\(port)，声音写进 \(blackHoleName)")
        setState(.waitingForServer)

        log(GrokL10n.refresh(force: true) ?? "Grok Bot 的翻译表已读")
        startFlagsCheck()
        watchGrokLaunch()

        // 桥刚启动：上次 App 退出 / 重新编译时可能留着一通没挂的（没人截声，声音从 Mac 喇叭出来）。先挂掉
        ctl.async { [self] in
            ensureGrokVisible()
            answerSwitchDialog(accept: false)
            if find(.hangUp) != nil || callElsewhere() || grokRecording() {
                log("启动时发现 Grok Bot 里还有一通没挂的语音，挂掉")
                clickHangUp()
            }
        }

        // 一次只服务一个连接，每个连接一个线程（2026-11-30 审查：原来 accept 和 serve 在同一个线程，
        // 通话中第二台设备连上来没人理，要等服务器 12 秒超时）：
        //   - 正在通话 / 正在拨号 → 立刻回「占线」，断开新连接
        //   - 旧连接还连着但没在通话（残留）→ 顶掉旧的
        //   - 旧连接刚断、还在挂断收尾 → 等收尾完再接新的
        while true {
            let c = accept(srv, nil, nil)
            if c < 0 { continue }
            var one: Int32 = 1
            setsockopt(c, IPPROTO_TCP, TCP_NODELAY, &one, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            link.lock()
            if serving && !closing && (dialing || currentBot != nil) {
                link.unlock()
                log("通话中又来了一个连接，回占线")
                onEvent?(["event": "busy"])   // 只给 App（记成「占线」，不算没接通）；服务器那边收到的是下面这条 error
                Bridge.sendFrame(c, "E", ["event": "error", "msg": "另一台设备正在通话"])
                close(c)
                continue
            }
            if serving && client >= 0 { shutdown(client, SHUT_RDWR) }   // 顶掉没在通话的旧连接，它的线程自己收尾
            while serving { link.wait() }
            serving = true
            closing = false
            sendLock.lock(); client = c; sendLock.unlock()
            link.unlock()
            log("服务器连上了")
            setState(.idle)
            Thread { [self] in
                serve(c)
                link.lock(); closing = true; link.unlock()
                log("服务器断开了")
                ctl.sync { if currentBot != nil { hangUp(reason: "hangup") } }
                sendLock.lock(); client = -1; sendLock.unlock()
                close(c)
                setState(.waitingForServer)
                link.lock(); serving = false; link.broadcast(); link.unlock()
            }.start()
        }
    }

    private static func sendFrame(_ fd: Int32, _ type: Character, _ obj: [String: Any]) {
        guard let payload = try? JSONSerialization.data(withJSONObject: obj) else { return }
        var frame = Data([type.asciiValue!])
        withUnsafeBytes(of: UInt32(payload.count).bigEndian) { frame.append(contentsOf: $0) }
        frame.append(payload)
        frame.withUnsafeBytes { _ = Darwin.send(fd, $0.baseAddress!, frame.count, 0) }
    }

    // ---------------- 收
    private func readExact(_ fd: Int32, _ n: Int) -> Data? {
        var data = Data(count: n)
        var got = 0
        while got < n {
            let r = data.withUnsafeMutableBytes { recv(fd, $0.baseAddress! + got, n - got, 0) }
            if r <= 0 { return nil }
            got += r
        }
        return data
    }

    private func serve(_ fd: Int32) {
        while let head = readExact(fd, 5) {
            let type = head[0]
            let len = Int(head[1]) << 24 | Int(head[2]) << 16 | Int(head[3]) << 8 | Int(head[4])
            guard len <= 4 << 20, let body = len > 0 ? readExact(fd, len) : Data() else { return }
            switch type {
            case UInt8(ascii: "A"): playMic(body)
            case UInt8(ascii: "S"):
                let bot = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["bot"] as? String ?? "Jarvis"
                ctl.async { self.startCall(bot: bot) }
            case UInt8(ascii: "H"):
                // 已经在挂了：这时候再来的连接（挂断后马上又叫醒）要等收尾，不能回占线
                link.lock(); closing = true; link.unlock()
                ctl.async { if self.currentBot != nil { self.hangUp(reason: "hangup") } }
            default: break
            }
        }
    }

    // ---------------- 发
    private func send(_ type: Character, _ payload: Data) {
        sendLock.lock(); defer { sendLock.unlock() }
        guard client >= 0 else { return }
        var frame = Data([type.asciiValue!])
        let n = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: n) { frame.append(contentsOf: $0) }
        frame.append(payload)
        frame.withUnsafeBytes { p in
            var off = 0
            while off < frame.count {
                let r = Darwin.send(client, p.baseAddress! + off, frame.count - off, 0)
                if r <= 0 { return }
                off += r
            }
        }
    }

    private func event(_ obj: [String: Any]) {
        log("事件 \(obj)")
        onEvent?(obj)
        if let d = try? JSONSerialization.data(withJSONObject: obj) { send("E", d) }
    }

    // ---------------- Jarvis 的声音 → BlackHole
    private func playMic(_ pcm: Data) {
        let frames = pcm.count / 2
        guard frames > 0, let player, let buf = AVAudioPCMBuffer(pcmFormat: inFormat, frameCapacity: AVAudioFrameCount(frames)) else { return }
        buf.frameLength = AVAudioFrameCount(frames)
        let dst = buf.floatChannelData![0]
        pcm.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: Int16.self)
            for i in 0..<frames { dst[i] = Float(Int16(littleEndian: src[i])) / 32768 }
        }
        player.schedule(buf)
    }

    // ---------------- 通话
    /// Grok Bot 被隐藏（Cmd+H）时，它的界面信息不更新：通话已经开始了，读到的还是「Start voice chat」、没有「Hang up」。
    /// 2026-11-30 实测：这时每秒找不到挂断按钮，4 秒后误报对方挂断，声音截取一停就从 Mac 喇叭放出来，通话其实还在。
    /// 所以点按钮、看按钮之前先让它显示出来（不抢到最前面）。被别的窗口完全挡住没关系，只有隐藏不行。
    @discardableResult
    private func ensureGrokVisible() -> Bool {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: grokBundleID).first else { return false }
        var changed = false
        if app.isHidden {
            app.unhide()
            log("Grok Bot 被隐藏了，已让它显示出来（隐藏时读不到通话按钮）")
            changed = true
        }
        // 最小化也一样读不到（2026-11-30 审查：桥看到过期的「Start voice chat」以为挂了，Grok 那通又开了 2–5 分钟）
        if AX.unminimize(grokBundleID) {
            log("Grok Bot 窗口最小化了，已还原（最小化时读不到通话按钮；可以被别的窗口挡住，不能最小化）")
            changed = true
        }
        if changed { Thread.sleep(forTimeInterval: 0.8) }
        return changed
    }

    private func startCall(bot: String) {
        if currentBot != nil { event(["event": "call_started", "again": true]); return }
        stopRecheck()
        link.lock(); dialing = true; link.unlock()
        defer { link.lock(); dialing = false; link.unlock() }
        // 锁屏时点不了 Grok Bot 的按钮：不用白等 9 秒，直接告诉板子（板子显示「Mac 已锁屏」）
        if AX.screenLocked {
            let msg = "Mac 锁屏了，点不了 Grok Bot 的按钮"
            event(["event": "error", "msg": msg])
            setState(.problem(msg))
            return
        }
        stopCleanup()   // 残留的那通（如果有）下面拨号前会挂掉
        // 12-03 实测：通话中退出 Grok Bot 后，下一通直接报「Bot 未找到」。没开就带参数打开它，等界面出来再拨
        var freshLaunch = false
        if NSRunningApplication.runningApplications(withBundleIdentifier: grokBundleID).first == nil {
            freshLaunch = true
            guard launchGrok(waitUI: 7) else {
                let msg = "Grok Bot 没在运行，打开它也没等到界面"
                event(["event": "error", "msg": msg])
                setState(.problem(msg))
                return
            }
        }
        ensureGrokVisible()
        // 2026-11-30：Grok Bot 里还挂着上一通（桥以为挂了其实没挂）时没有「Start voice chat」，之后每次都拨不通。先挂掉再拨
        let deadline = Date().addingTimeInterval(Bridge.kDialBudget)
        answerSwitchDialog(accept: false)   // 上次留下的弹窗先关掉，不然下面什么都读不到
        if find(.hangUp) != nil || callElsewhere() || grokRecording() {
            log("Grok Bot 里还有一通没挂的语音，先挂掉")
            clickHangUp(until: deadline.addingTimeInterval(-4))
        }
        // 先切到这个 bot 的聊天，再点开始语音。
        // 换了 bot 要等聊天页切过去（0.6 秒），不然会点到上一个 bot 的开始语音；和上次同一个 bot 只等一下（2026-11-30 审查）
        // **点不到这个 bot 就不拨**（2026-12-01 审查）。原来点不到只记一行日志，照样去点「Start voice chat」，
        // 拨的是 Grok Bot 当时开着的那个聊天：设备上选的是 A、接通的是 B，桥还照报接通，谁都不知道打错了。
        // 以前名单只有配置里写死的 3 个，都在侧边栏最上面；现在 App 里能把任意 bot 放进名单，
        // 而 Grok Bot 的侧边栏只画看得见的那几行（窗口矮、bot 多、开了只看未读、分组折叠时，有的行不在界面里）
        var picked = pressBot(bot)
        if picked { Thread.sleep(forTimeInterval: bot == lastStartedBot ? 0.15 : 0.6) }
        else { log("没点到侧边栏的「\(bot)」") }
        var started = picked && pressStart(within: 2.0)
        if !started && Date() < deadline.addingTimeInterval(-3) {
            // 上一通其实没挂掉就没有开始语音按钮。原来 1.5 秒找不到就报错，用户得再喊一次（11-30 一天 3 次）；
            // 现在先挂掉残留的那通、重新点 bot，再等一轮。整个拨号不超过 kDialBudget（服务器 12 秒就放弃）
            log(picked ? "2 秒没等到「Start voice chat」，先挂掉可能残留的上一通再试"
                       : "先挂掉可能残留的上一通，再找一次「\(bot)」")
            ensureGrokVisible()
            clickHangUp(until: deadline.addingTimeInterval(-2))
            picked = pressBot(bot)
            if picked {
                Thread.sleep(forTimeInterval: 0.6)
                started = pressStart(within: max(0.3, deadline.timeIntervalSinceNow))
            }
        }
        // 12-03 自测：Grok Bot 刚打开时按钮先出来、页面还没好，点了「开始语音」没反应，桥却报接通，板子干等。
        // 刚打开的这种：点完看它真开始了没有（在录音 / 出现挂断），没有就再点一次
        if started && freshLaunch {
            func began(_ s: TimeInterval) -> Bool {
                let end = Date().addingTimeInterval(s)
                while Date() < end {
                    if grokRecording() || find(.hangUp) != nil { return true }
                    Thread.sleep(forTimeInterval: 0.25)
                }
                return false
            }
            if !began(2.5) {
                log("Grok Bot 刚打开，点了「开始语音」没反应，再点一次")
                started = pressStart(within: 1.0) && began(2.5)
                if !started { log("⚠️ 再点一次也没开始") }
            }
        }
        guard started else {
            // 服务器按这句话里的「侧边栏」给板子显示「Bot 未找到」（grokCall._device_msg），别的显示「Grok Bot 未接通」
            let msg = picked
                ? "没找到「开始语音」按钮（Grok Bot 没开？输入框里有字？屏幕锁了？）"
                : "Grok Bot 侧边栏里没找到「\(bot)」（窗口太矮没显示出来？开了只看未读？在折叠的分组里？）"
            event(["event": "error", "msg": msg])
            setState(.problem(msg))
            return
        }
        do {
            tap = try AppTap(bundlePrefix: grokBundleID, mute: true) { [weak self] buf in self?.forward(buf) }
            converter = AVAudioConverter(from: tap!.format, to: outFormat)
        } catch {
            // 截不到声音这通就没法用（板子听不到 Grok，Grok 的声音还会从 Mac 喇叭出来）：挂掉，不报接通。
            // 2026-11-30 审查：原来报完错还接着发 call_started，事件里同一次叫醒记成一次失败加一次接通
            tap = nil
            converter = nil
            event(["event": "error", "msg": "截不到 Grok Bot 的声音：\(error.localizedDescription)"])
            clickHangUp(until: Date().addingTimeInterval(3))
            return
        }
        lastTapAt = Date()
        micChecked = false
        micCheckTries = 0
        currentBot = bot
        lastStartedBot = bot
        missedHangup = 0
        sawHangup = false
        blindChecks = 0
        player?.flush()   // 12-03 审查：上一通没放完的声音不带进这一通
        event(["event": "call_started"])
        setState(.inCall(bot: bot))
        startWatch()
    }

    /// 整个拨号（挂残留 + 点 bot + 点开始 + 重试）最多这么久。服务器等 12 秒就放弃并告诉板子出错，
    /// 桥再晚接通就成了「板子已报错、Grok 那边却通了」（2026-11-30 审查）
    static let kDialBudget: TimeInterval = 9

    /// Grok Bot 的弹窗「End the current voice chat?」（按钮 Cancel / End and chat）：上一个 bot 的通话还开着时
    /// 去点另一个 bot 的开始语音就会弹。弹着的时候别的按钮全读不到，桥什么都点不了（2026-11-30 多 bot 后发现，卡了 10 分钟）。
    /// accept = true 点「End and chat」（结束旧的、打给新的），false 点「Cancel」。返回 true = 有弹窗并点掉了
    @discardableResult
    private func answerSwitchDialog(accept: Bool) -> Bool {
        guard find(.endAndChat) != nil else { return false }
        press(accept ? .endAndChat : .cancel)
        log("Grok Bot 弹了「End the current voice chat?」，已点「\(accept ? "End and chat" : "Cancel")」")
        Thread.sleep(forTimeInterval: 0.4)
        return true
    }

    /// 通话开着、但 Grok Bot 正显示别的 bot 的聊天时，页面上没有「Hang up」，有「Start voice chat」（那个 bot 的）
    /// 和「Return to the voice chat with <bot>」。2026-11-30 实测：以前桥这时 3 秒后报对方挂断、停掉截声，通话其实还开着。
    /// Grok Bot（Electron）窗口被别的窗口完全挡住时，Chromium 会停掉页面刷新：通话照常，界面却停在接通前，
    /// 桥读不到「Hang up」、挂不断（2026-12-02，Jarvis App 窗口正好盖住它，一晚 4 通各多开 6–17 分钟）。
    /// 带这两个 Chromium 参数启动就不会停。参数只在这次启动有效（Grok Bot 重启 / 自动更新 / Mac 重启后就没了），
    /// 所以每分钟看一次：没带参数、没在通话、你也没在用它（不在最前面）时，后台退出再带参数打开。
    static let grokFlags = ["--disable-backgrounding-occluded-windows", "--disable-renderer-backgrounding"]

    private func grokCommandLine(_ pid: pid_t) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-o", "command=", "-p", String(pid)]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        p.waitUntilExit()
        return String(data: out.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }

    private var launchObserver: NSObjectProtocol?

    private func startFlagsCheck() {
        let t = DispatchSource.makeTimerSource(queue: ctl)
        t.schedule(deadline: .now() + 5, repeating: 60)
        t.setEventHandler { [weak self] in self?.ensureGrokFlags() }
        t.resume()
        flagsTimer = t
    }

    /// Grok Bot 一启动就看它带没带参数（12-03 实测：通话中退出后你手动打开它，没带参数，
    /// 窗口被挡住时界面不刷新，之后一分钟里每次叫醒都「找不到开始语音」，要等每分钟一次的检查才修好）
    private func watchGrokLaunch() {
        launchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: nil
        ) { [weak self] note in
            guard let self,
                  (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == grokBundleID
            else { return }
            // 等它把窗口画出来（太早结束它会弹「意外退出」）；ctl 队列 = 不和拨号撞车
            ctl.asyncAfter(deadline: .now() + 3) { [weak self] in self?.ensureGrokFlags(evenIfActive: true) }
        }
    }

    /// 带参数打开 Grok Bot（不抢前台），等「开始语音」按钮或侧边栏出来。返回界面出来没有
    @discardableResult
    private func launchGrok(waitUI: TimeInterval) -> Bool {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: grokBundleID) else {
            log("⚠️ 没装 Grok Bot（\(grokBundleID)）")
            return false
        }
        log("Grok Bot 没开，带参数打开它")
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.arguments = Bridge.grokFlags
        cfg.activates = false
        let done = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { [weak self] _, err in
            if let err { self?.log("⚠️ 打开 Grok Bot 失败：\(err.localizedDescription)") }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 5)
        let end = Date().addingTimeInterval(waitUI)
        while Date() < end {
            if find(.start) != nil {
                Thread.sleep(forTimeInterval: 2.0)   // 按钮先出来、页面还没好，马上点没反应（12-03 自测）
                log("Grok Bot 已打开")
                return true
            }
            Thread.sleep(forTimeInterval: 0.3)
        }
        log("⚠️ Grok Bot 打开了，\(Int(waitUI)) 秒没等到界面")
        return false
    }

    /// 在 ctl 队列上跑（和拨号、挂断串行）。evenIfActive：刚被手动打开时你多半正看着它，也照样换
    private func ensureGrokFlags(evenIfActive: Bool = false) {
        // 顺便看 Grok Bot 更新了没有（app.asar 变了就重读翻译表）
        if let msg = GrokL10n.refresh() { log(msg) }
        guard currentBot == nil,
              let app = NSRunningApplication.runningApplications(withBundleIdentifier: grokBundleID).first,
              let url = app.bundleURL else { return }
        let cmd = grokCommandLine(app.processIdentifier)
        guard !cmd.isEmpty, !Bridge.grokFlags.allSatisfy({ cmd.contains($0) }) else { return }
        if (app.isActive && !evenIfActive) || grokRecording() { return }   // 你正在用它 / 有通话：下一分钟再看
        log("Grok Bot 没带「被挡住也照常刷新」参数（\(evenIfActive ? "刚被手动打开" : "定时检查")）（窗口被挡住时界面会停，桥挂不断电话），后台重新打开它")
        app.terminate()
        let end = Date().addingTimeInterval(10)
        while !app.isTerminated && Date() < end { Thread.sleep(forTimeInterval: 0.2) }
        guard app.isTerminated else { log("⚠️ Grok Bot 10 秒没退出，下一分钟再试"); return }
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.arguments = Bridge.grokFlags
        cfg.activates = false
        let done = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: url, configuration: cfg) { [weak self] _, err in
            if let err { self?.log("⚠️ 重新打开 Grok Bot 失败：\(err.localizedDescription)") }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 15)
        // 等界面出来再放行拨号
        let ready = Date().addingTimeInterval(10)
        while Date() < ready && find(.start) == nil { Thread.sleep(forTimeInterval: 0.5) }
        log("Grok Bot 已带参数重新打开")
    }

    /// 通话自己断了：Grok Bot 界面上有出错提示（「The call ended unexpectedly」等，任意语言）就报 error，
    /// 否则报 dropped（多半是 Grok 自己挂的，比如你说了拜拜）。12-03 B6：error 时板子显示「Grok 通话已中断」
    private func droppedReason() -> String {
        let pats = GrokL10n.patterns(.callError)
        if let hit = AX.hasText(grokBundleID, where: { s in pats.contains { $0.matches(s) } }) {
            log("Grok Bot 界面上有出错提示「\(hit)」，按通话出错报")
            return "error"
        }
        return "dropped"
    }

    private func callElsewhere() -> Bool { find(.returnToCall) != nil }

    /// 在 Grok Bot 里找某个按钮：任意语言的写法都算（读它自带的翻译表，见 GrokL10n； C1）
    private func find(_ b: GrokButton) -> AXUIElement? {
        let pats = GrokL10n.patterns(b)
        return AX.findButton(grokBundleID) { name in pats.contains { $0.matches(name) } }
    }

    @discardableResult
    private func press(_ b: GrokButton) -> Bool {
        guard let e = find(b) else { return false }
        return AXUIElementPerformAction(e, kAXPressAction as CFString) == .success
    }

    /// Grok Bot 此刻在不在录音（= 有通话开着）。系统层面的状态，不受界面刷不刷新影响。
    private func grokRecording() -> Bool { !Audio.inputDevicesInUse(bundlePrefix: grokBundleID).isEmpty }

    /// 2026-12-02（Grok Bot 1.6.0）：窗口被别的窗口挡住时，Grok Bot 的网页界面会停止刷新——通话照常在跑，
    /// 界面树却一直是接通前的样子（没有「Hang up」、只有「Start voice chat」），点不到挂断，那通开了 6–17 分钟。
    /// 这时用菜单「View → Reload」重新载入页面，通话随之断开。返回 true = 重载后 Grok Bot 不再录音。
    @discardableResult
    private func reloadGrokToHangUp() -> Bool {
        // 按快捷键 ⌘R 找菜单项（界面是中文时菜单不叫 View / Reload）；找不到再按英文名字找
        let via: String
        if let title = AX.pressMenuItem(grokBundleID, cmdChar: "R") {
            via = "菜单「\(title)」（⌘R）"
        } else if AX.pressMenu(grokBundleID, ["View", "Reload"]) {
            via = "「View → Reload」"
        } else {
            log("⚠️ 界面读不到挂断按钮，想用菜单重新载入（⌘R）挂断，但点不到菜单")
            return false
        }
        log("界面没刷新、读不到「Hang up」，Grok Bot 还在录音：用\(via)挂断")
        let end = Date().addingTimeInterval(4)
        while Date() < end && grokRecording() { Thread.sleep(forTimeInterval: 0.2) }
        let ok = !grokRecording()
        // 等页面重新载入出按钮，后面还要点侧边栏、开始语音
        let ready = Date().addingTimeInterval(6)
        while Date() < ready && find(.start) == nil { Thread.sleep(forTimeInterval: 0.3) }
        if !ok { log("⚠️ Reload 后 Grok Bot 还在录音") }
        return ok
    }

    /// 点侧边栏里的 bot。那一行按钮的名字 = bot 名字，后面可能跟着用「, 」隔开的状态：
    /// 「, Main Bot」「, Unread activity」「, Needs attention」「, Working」（Grok Bot 1.4.0；12-01 实测主 bot 是
    /// 「Jarvis, Main Bot, Unread activity」）。所以只认「完全同名」或「名字 + ", " 开头」的按钮。
    /// 原来是「名字里包含就算」：会点到「Threads for <bot>」「Return to the voice chat with <bot>」这类按钮
    /// （点了不换聊天，却算点到了），「女娲」那行带着状态时还会点到「女娲（旧）」。
    private func pressBot(_ bot: String) -> Bool {
        let want = Bridge.squash(bot)
        return AX.press(grokBundleID) { Bridge.isBotRow($0, want) }
    }

    /// 连续的空白压成一个空格、去掉首尾（Grok Bot 侧边栏显示名字时也这么做）
    static func squash(_ s: String) -> String {
        s.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    static func isBotRow(_ buttonName: String, _ want: String) -> Bool {
        let n = squash(buttonName)
        return n == want || n.hasPrefix(want + ", ")
    }

    /// 每 0.1 秒找一次「Start voice chat」并点它，点到就返回 true
    private func pressStart(within seconds: TimeInterval) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            if press(.start) { return true }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < end
        return false
    }

    /// 点「Hang up」直到「Start voice chat」回来才算挂掉。
    /// 2026-11-30：原来是「第二次没找到 Hang up 就算挂了」，可界面没更新时一开始就读不到 Hang up，
    /// 一下没点就当挂了，Grok Bot 那通一直开着（挂了快 5 小时），之后每次呼叫都报「没找到开始语音」。
    private func clickHangUp(until: Date = Date().addingTimeInterval(5)) {
        answerSwitchDialog(accept: false)
        var stale = 0      // 读不到「Hang up」、Grok Bot 却还在录音的次数（界面没刷新）
        var reloaded = false
        repeat {
            if find(.hangUp) != nil {
                press(.hangUp)
                stale = 0
            } else if press(.returnToCall) {
                // 通话在别的 bot 的页面上：先回到那一页，下一轮再点 Hang up
            } else if grokRecording() {
                // 界面上没有挂断按钮，可 Grok Bot 还在录音：界面卡住了（2026-12-02）。等 1.5 秒确认不是刚挂断的余音，再 Reload
                stale += 1
                if stale >= 3 && !reloaded {
                    reloaded = true
                    if reloadGrokToHangUp() { return }
                }
            } else if find(.start) != nil {
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < until
        log("⚠️ 等不到「Start voice chat」，可能没挂断\(AX.screenLocked ? "（Mac 锁屏了）" : "")，每 5 秒再试")
        startCleanup()
    }

    /// 挂断没成功时（最常见是通话中 Mac 锁屏了，按钮点不了），那通会一直开着、花额度。
    /// 每 5 秒看一次：能读到界面了就把它挂掉；读到的是「Start voice chat」说明已经没有通话，停。新的一通开始时也停。
    /// 有上限：Grok Bot 退出了就停；没锁屏的情况下试满 24 轮（2 分钟）还没看到「Start voice chat」也停——
    /// 不管这 24 轮里是读不到按钮、还是每轮都点了 Hang up 却没挂掉——不然会永远每 5 秒把 Grok Bot 窗口从最小化里
    /// 拉出来一次。锁屏期间不计数，等解锁。
    private func startCleanup() {
        guard cleanupTimer == nil else { return }
        var tries = 0
        let t = DispatchSource.makeTimerSource(queue: ctl)
        t.schedule(deadline: .now() + 5, repeating: 5)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            if self.currentBot != nil { self.stopCleanup(); return }
            if NSRunningApplication.runningApplications(withBundleIdentifier: grokBundleID).isEmpty {
                self.log("补挂：Grok Bot 已经退出，不用挂了")
                self.stopCleanup()
                return
            }
            if AX.screenLocked { return }
            tries += 1
            if tries > 24 {
                self.log("⚠️ 补挂：试了 2 分钟还没确认挂掉（读不到通话按钮，或点了 Hang up 没反应），不再试（下次叫醒时拨号前会再处理）")
                self.stopCleanup()
                return
            }
            self.ensureGrokVisible()
            self.answerSwitchDialog(accept: false)
            if find(.hangUp) != nil {
                press(.hangUp)
                self.log("补挂：上次没挂掉的那通，已点 Hang up")
            } else if press(.returnToCall) {
                // 在别的 bot 的页面上：先回通话页，下一轮点 Hang up
            } else if self.grokRecording() {
                if self.reloadGrokToHangUp() { self.log("补挂：已用 Reload 挂掉"); self.stopCleanup() }
            } else if find(.start) != nil {
                self.log("补挂：Grok Bot 里已经没有通话了")
                self.stopCleanup()
            }
        }
        t.resume()
        cleanupTimer = t
    }

    private func stopCleanup() {
        cleanupTimer?.cancel()
        cleanupTimer = nil
    }

    /// 挂断后 Grok Bot 会播一声约 0.24 秒的提示音。截声一停，它的声音就回到 Mac 扬声器：
    /// 提示音还没播完就停截声，后半截会从扬声器冒出来（一声很短的爆破）。
    /// 2026-12-01 查系统声音日志：昨晚到现在 5 次，每次漏 30–120 毫秒，板子挂断的通话约一半会碰上。
    /// 所以等 Grok Bot 连续 4 次采样（间隔 50 毫秒，约 0.15 秒）都不在出声再停截声；最多等 1.2 秒（它一直在出声就不等了）。
    /// 「不在出声」看的是它的输出流在不在跑，不是音量。
    private func waitGrokSilent() {
        let end = Date().addingTimeInterval(1.2)
        var quiet = 0
        while Date() < end {
            let playing = Audio.processes().contains { $0.bundle.hasPrefix(grokBundleID) && $0.running }
            quiet = playing ? 0 : quiet + 1
            if quiet >= 4 { return }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }

    private func hangUp(reason: String, keepProblem: Bool = false) {
        stopWatch()
        if reason == "hangup" {
            ensureGrokVisible()
            clickHangUp()
            waitGrokSilent()
        }
        tap?.stop()
        tap = nil
        converter = nil
        currentBot = nil
        player?.flush()   // 12-03 审查：挂断后不再往 Grok 的麦克风里放这一通积压的声音
        event(["event": "call_ended", "reason": reason])
        if !keepProblem { setState(client >= 0 ? .idle : .waitingForServer) }
        if reason == "dropped" { startRecheck() }
    }

    /// 报了「对方挂断」之后再看 15 秒：「Hang up」又出现 = 刚才是误判，通话其实还开着（没人截声，声音正从 Mac 喇叭出来）。
    /// 记一条日志和事件，并把那通挂掉。2026-11-30 审查：一天 49 通里 20 通记成对方挂断，日志分不出真假，用这个来数。
    /// Grok Bot 已经退出的那种不用查。下一次拨号开始时停掉（拨号自己会处理残留的通话）。
    private func startRecheck() {
        stopRecheck()
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: grokBundleID).isEmpty else { return }
        var left = 15
        let t = DispatchSource.makeTimerSource(queue: ctl)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in
            guard let self else { return }
            left -= 1
            if self.currentBot != nil || left <= 0 { self.stopRecheck(); return }
            guard find(.hangUp) != nil || self.callElsewhere() || self.grokRecording() else { return }
            self.stopRecheck()
            self.log("⚠️ 误判：\(15 - left) 秒前报了对方挂断，可 Grok Bot 那通还开着，现在挂掉")
            self.onEvent?(["event": "false_drop", "after": 15 - left])
            self.clickHangUp()
        }
        t.resume()
        recheckTimer = t
    }

    private func stopRecheck() {
        recheckTimer?.cancel()
        recheckTimer = nil
    }

    /// 每秒看一眼挂断按钮还在不在；连续 3 次「Hang up 不在、Start voice chat 回来了」才算通话自己断了（多半是 Jarvis 自己挂了）。
    /// 只有这次通话里**看到过**挂断按钮，之后不见了才算断：一次都没看到说明读不到 Grok Bot 的界面（见 ensureGrokVisible），
    /// 不能当成挂断——那样会停掉声音截取，通话还在、声音从 Mac 喇叭出来。
    /// 2026-11-30（StopWatch 上发现）：聊了几句后 Hang up 读不到 3 秒就报了 dropped，可 Grok Bot 的通话又开了 13 秒，
    /// 这段声音全从 Mac 喇叭出来。所以光"找不到 Hang up"不算，两个按钮都找不到就当读不到界面，继续截声。
    private func startWatch() {
        let t = DispatchSource.makeTimerSource(queue: ctl)
        t.schedule(deadline: .now() + 1, repeating: 1)
        t.setEventHandler { [weak self] in
            guard let self, self.currentBot != nil else { return }
            // Grok Bot 退出 / 崩了：通话肯定没了。原来这里读不到任何按钮，一直当成「读不到界面」，
            // 通话状态卡到板子那边超时，这期间别的设备全被回占线（2026-11-30 审查）
            if NSRunningApplication.runningApplications(withBundleIdentifier: grokBundleID).isEmpty {
                self.log("通话中 Grok Bot 退出了，结束这一通")
                self.hangUp(reason: "quit")   // 12-03 B6：服务器让板子显示「Grok Bot 已退出」
                return
            }
            if self.ensureGrokVisible() { self.missedHangup = 0; return }   // 刚从隐藏里拉出来，下一秒再看
            // 截声是绑在拨号那一刻的 Mac 默认输出设备上的。那个设备中途没了（耳机断开、显示器关了）数据就停，
            // 板子再也听不到 Grok。3 秒没数据就重新截一次（放音那边 DevicePlayer 早就有同样的自愈）
            if Date().timeIntervalSince(self.lastTapAt) > 3 {
                self.log("⚠️ 3 秒没截到 Grok Bot 的声音数据（Mac 的输出设备变了？），重新截")
                self.tap?.stop()
                self.tap = nil
                self.lastTapAt = Date()
                do {
                    self.tap = try AppTap(bundlePrefix: grokBundleID, mute: true) { [weak self] buf in self?.forward(buf) }
                    self.converter = AVAudioConverter(from: self.tap!.format, to: self.outFormat)
                } catch {
                    self.log("重新截声失败：\(error.localizedDescription)，3 秒后再试")
                }
            }
            // Grok Bot 这通用的麦克风必须是 BlackHole（板子的声音是写进 BlackHole 的）。被改成别的（比如系统默认）时，
            // Grok 听到的是 Mac 旁边的声音而不是板子的：既没法对话，又会偷听房间。
            // 接通后麦克风要过一会儿才打开，所以每秒看一次，读到了就定；10 秒都读不到就不查了
            if !self.micChecked && self.micCheckTries < 10 {
                self.micCheckTries += 1
                let mics = Audio.inputDevicesInUse(bundlePrefix: grokBundleID)
                if !mics.isEmpty {
                    self.micChecked = true
                    self.log("Grok Bot 这通用的麦克风：\(mics.joined(separator: "、"))")
                    self.onEvent?(["event": "mic", "ok": mics.contains(where: { $0.localizedCaseInsensitiveContains(blackHoleName) })])   // 只给 App（首次引导「试通话」）
                    if !mics.contains(where: { $0.localizedCaseInsensitiveContains(blackHoleName) }) {
                        let msg = "Grok Bot 的麦克风不是 BlackHole（现在是 \(mics.joined(separator: "、"))），请在 Grok Bot 设置里改回 BlackHole 2ch"
                        self.event(["event": "error", "msg": msg])
                        self.setState(.problem(msg))
                        self.hangUp(reason: "hangup", keepProblem: true)
                        return
                    }
                }
            }
            // 点了开始语音却弹了「End the current voice chat?」：别的 bot 还有一通没挂。点「End and chat」换到这一通
            if !self.sawHangup, self.answerSwitchDialog(accept: true) { return }
            if find(.hangUp) != nil || self.callElsewhere() {
                self.sawHangup = true
                self.missedHangup = 0
            } else if self.micChecked {
                // 2026-12-02：界面会停止刷新（窗口被挡住），按钮不可信。麦克风确认开过之后，以「Grok Bot 还在不在录音」为准：
                // 还在录 = 通话还在；连续 3 秒不录了、也没有挂断按钮 = 对方挂了（比如你说「走吧」Grok 自己挂断）
                if self.grokRecording() {
                    self.missedHangup = 0
                    self.blindChecks += 1
                    if self.blindChecks == 5 && !self.sawHangup { self.log("界面上读不到「Hang up」（界面没刷新？），Grok Bot 在录音，按通话还在处理") }
                } else {
                    self.missedHangup += 1
                    self.log("通话中 Grok Bot 不录音了、也没看到「Hang up」（第 \(self.missedHangup) 次）")
                    if self.missedHangup >= 3 { self.hangUp(reason: self.droppedReason()) }
                }
            } else if self.sawHangup {
                guard find(.start) != nil else {
                    // 两个按钮都读不到：界面读不出来，不是挂断
                    if self.missedHangup > 0 || self.blindChecks % 10 == 0 {
                        self.log("⚠️ 通话中读不到「Hang up」也读不到「Start voice chat」，当成读不到界面，继续截声")
                    }
                    self.missedHangup = 0
                    self.blindChecks += 1
                    return
                }
                self.missedHangup += 1
                self.log("通话中没看到「Hang up」、看到了「Start voice chat」（第 \(self.missedHangup) 次）")
                if self.missedHangup >= 3 { self.hangUp(reason: self.droppedReason()) }
            } else {
                self.blindChecks += 1
                if self.blindChecks == 5 { self.log("⚠️ 接通后一直读不到「Hang up」按钮（Grok Bot 最小化了？），通话继续，不当成挂断") }
            }
        }
        t.resume()
        watchTimer = t
    }

    private func stopWatch() {
        watchTimer?.cancel()
        watchTimer = nil
    }

    // ---------------- Grok Bot 的声音 → 服务器（24k 单声道 s16le）
    private func forward(_ buf: AVAudioPCMBuffer) {
        lastTapAt = Date()
        guard let converter else { return }
        let cap = AVAudioFrameCount(Double(buf.frameLength) * outFormat.sampleRate / buf.format.sampleRate) + 16
        guard let out = AVAudioPCMBuffer(pcmFormat: outFormat, frameCapacity: cap) else { return }
        var given = false
        var err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return buf
        }
        guard err == nil, out.frameLength > 0, let p = out.int16ChannelData else { return }
        send("A", Data(bytes: p[0], count: Int(out.frameLength) * 2))
    }
}
