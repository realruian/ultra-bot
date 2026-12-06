// 不带参数：启动 App。带调试命令：在命令行里做一件事就退出（权限跟着 App 走，所以调试也要从 App 里跑）：
//   open -n -a /Applications/Jarvis.app --stdout 日志 --stderr 日志 --args <命令> …
//     devices                                列出声音设备和有声音对象的进程
//     play <音频文件> <设备名片段>              把音频放到指定设备（比如 BlackHole）
//     tap <bundle 前缀|*> <out.wav> <秒> [--mute]   只截某个 App 的声音
//     press <bundleID> <按钮名> [延迟秒]       按名字点按钮
//     grokl10n                                只读：打印 Grok Bot 各按钮收到的各语言写法，有权限时再看现在界面上找得到哪几个、⌘R 是哪个菜单（不点）
//     loginitem [on|off]                      查 / 改开机自启
//     bridge [端口]                           不开窗口，只跑接线桥
//     snapshot <out.png> [页面] [light|dark]  不开窗口，把整个窗口（侧栏 + 页面，默认总览）渲染成 PNG，查视觉用

import AppKit
import AVFoundation
import BridgeCore
import Foundation
import ServiceManagement

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    exit(1)
}

func cmdDevices() {
    print("== 声音设备（输入声道 / 输出声道）")
    for d in Audio.devices() { print("  [\(d.id)] \(d.name)  in=\(d.ins) out=\(d.outs)  uid=\(d.uid)") }
    print("== 有声音对象的进程（running=正在出声）")
    for p in Audio.processes() { print("  [\(p.id)] pid=\(p.pid) \(p.bundle) running=\(p.running)") }
}

func cmdPlay(_ path: String, _ deviceName: String) {
    let file: AVAudioFile
    do { file = try AVAudioFile(forReading: URL(fileURLWithPath: path)) } catch { fail("打不开音频：\(error)") }
    guard let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { fail("内存不够") }
    try? file.read(into: buf)
    // 放音引擎要用主线程：放到后台线程等结束，主线程跑 runloop
    DispatchQueue.global().async {
        let p: DevicePlayer
        do { p = try DevicePlayer(deviceName: deviceName, format: file.processingFormat) } catch { fail(error.localizedDescription) }
        let done = DispatchSemaphore(value: 0)
        p.schedule(buf) { done.signal() }
        print("放音中 → \(deviceName)，\(String(format: "%.1f", Double(file.length) / file.processingFormat.sampleRate)) 秒")
        done.wait()
        Thread.sleep(forTimeInterval: 0.3)
        exit(0)
    }
    dispatchMain()
}

func cmdTap(_ bundlePrefix: String, _ outPath: String, _ seconds: Double, mute: Bool) {
    var peak: Float = 0
    var frames: Int64 = 0
    var file: AVAudioFile?
    let tap: AppTap
    do {
        tap = try AppTap(bundlePrefix: bundlePrefix, mute: mute) { buf in
            if file == nil { file = try? AVAudioFile(forWriting: URL(fileURLWithPath: outPath), settings: buf.format.settings) }
            if let ch = buf.floatChannelData {
                for c in 0..<Int(buf.format.channelCount) {
                    for i in 0..<Int(buf.frameLength) { peak = max(peak, abs(ch[c][i])) }
                }
            }
            frames += Int64(buf.frameLength)
            try? file?.write(from: buf)
        }
    } catch { fail(error.localizedDescription) }
    print("录制中 \(seconds) 秒，格式 \(tap.format.sampleRate)Hz × \(tap.format.channelCount)，mute=\(mute)")
    Thread.sleep(forTimeInterval: seconds)
    tap.stop()
    print(String(format: "完成：%.1f 秒，峰值 %.3f → %@", Double(frames) / tap.format.sampleRate, peak, outPath))
}

func cmdPress(_ bundleID: String, _ title: String, delay: Double) {
    if delay > 0 { Thread.sleep(forTimeInterval: delay) }
    guard AX.isTrusted else { AX.requestTrust(); fail("还没有辅助功能权限：系统设置 → 隐私与安全性 → 辅助功能，打开 Jarvis") }
    print("点击「\(title)」：\(AX.press(bundleID, title) ? "成功" : "没找到或失败")")
}

func cmdGrokL10n() {
    print(GrokL10n.refresh(force: true) ?? "")
    for b in GrokButton.allCases {
        let ps = GrokL10n.patterns(b)
        print("== \(b.label)（\(ps.count) 种）")
        print("   " + ps.map(\.description).joined(separator: " | "))
    }
    guard AX.isTrusted else { print("（没有辅助功能权限，不看界面。要看界面从 Jarvis.app 里跑）"); return }
    print("== 现在 Grok Bot 界面上")
    for b in GrokButton.allCases {
        let pats = GrokL10n.patterns(b)
        var hit = ""
        _ = AX.findButton(grokBundleID) { n in
            if pats.contains(where: { $0.matches(n) }) { hit = n; return true }
            return false
        }
        print("   \(b.label)：\(hit.isEmpty ? "没有" : "有「\(hit)」")")
    }
    if let m = AX.findMenuItem(grokBundleID, cmdChar: "R") { print("   ⌘R 菜单项：「\(m.title)」") } else { print("   ⌘R 菜单项：没找到") }
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "" {
case "devices": cmdDevices()
case "play" where args.count >= 4: cmdPlay(args[2], args[3])
case "tap" where args.count >= 5: cmdTap(args[2], args[3], Double(args[4]) ?? 10, mute: args.contains("--mute"))
case "grokl10n": cmdGrokL10n()
case "press" where args.count >= 4: cmdPress(args[2], args[3], delay: args.count >= 5 ? Double(args[4]) ?? 0 : 0)
case "loginitem":
    // 查 / 改开机自启：loginitem [on|off]
    let svc = SMAppService.mainApp
    do {
        if args.count >= 3 && args[2] == "on" { try svc.register() }
        if args.count >= 3 && args[2] == "off" { try svc.unregister() }
    } catch { print("操作失败：\(error)") }
    let names: [SMAppService.Status: String] = [.notRegistered: "没注册", .enabled: "已开启", .requiresApproval: "要在系统设置里允许", .notFound: "找不到（被用户在系统设置里关掉，或 App 位置不对）"]
    print("开机自启：\(names[svc.status] ?? "\(svc.status.rawValue)")")
case "server":
    // 服务器由谁管：server [register|unregister|restart]（C2：安装包的后台项）
    do {
        if args.count >= 3 && args[2] == "register" { try ServerHost.register() }
        if args.count >= 3 && args[2] == "unregister" { try ServerHost.unregister() }
        if args.count >= 3 && args[2] == "restart" { ServerHost.restart() }
    } catch { print("操作失败：\(error)") }
    print("在用：\(ServerHost.mode.rawValue)")
    print("旧版 launchd 服务：\(ServerHost.legacyLoaded ? "装着" : "没有")")
    print("安装包：\(ServerHost.bundledInstalled ? "装了" : "没装")（\(ServerHost.bundledServer.path)）")
    print("Jarvis 后台项：\(ServerHost.statusName(ServerHost.agent.status))")
    print("数据目录：\(ServerHost.dataDir.path)")
case "bridge":
    Bridge(port: args.count >= 3 ? UInt16(args[2]) ?? 47800 : 47800).start()
    dispatchMain()
case "facestrip" where args.count >= 4:   // facestrip <out.png> <状态,状态,…>：每个状态放 0.8 秒后各画一帧，横排成一张图（查设备原表情）
    MainActor.assumeIsolated {
        let states = args[3].split(separator: ",").map(String.init)
        guard LiveFaceEngine.ready else { print("没有 gbface.bin"); exit(1) }
        let px = 240
        var imgs: [CGImage] = []
        for st in states {
            _ = LiveFaceEngine.frame("strip", state: st, px: px, bg: 0, eye: 0xF2F4F6)
            Thread.sleep(forTimeInterval: 0.8)
            if let im = LiveFaceEngine.frame("strip", state: st, px: px, bg: 0, eye: 0xF2F4F6) { imgs.append(im) }
        }
        let ctx = CGContext(data: nil, width: px * imgs.count, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (i, im) in imgs.enumerated() { ctx.draw(im, in: CGRect(x: i * px, y: 0, width: px, height: px)) }
        let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[2]))
        print("ok \(imgs.count)")
    }
case "snapshot" where args.count >= 3:
    MainActor.assumeIsolated { SnapshotCmd.run(out: args[2], page: args.count >= 4 ? args[3] : "overview", theme: args.count >= 5 ? args[4] : "light", width: args.count >= 6 ? CGFloat(Double(args[5]) ?? 1180) : 1180) }
default:
    relaunchFromOriginalIfTranslocated()
    XiaoYuanApp.main()
}

/// 12-06 交付验收：从网上下载的 App 带隔离属性，就算已经拖进「应用程序」、用户也在「隐私与安全性」里点过「仍要打开」，
/// 系统仍可能把它复制到临时位置（AppTranslocation）运行 → 后台项注册不了、引导以为没拖进来。
/// 这时找到原件：在「应用程序」里就去掉原件的隔离属性，从原件重新打开自己；还在 DMG 里就照旧提示拖进去
func relaunchFromOriginalIfTranslocated() {
    let me = Bundle.main.bundleURL
    // 12-06 审查：只重开一次（去不掉隔离属性时原件打开还会被挪走，不加这个会无限重开）
    guard me.path.contains("/AppTranslocation/"), ProcessInfo.processInfo.environment["JARVIS_RELAUNCHED"] == nil,
          let h = dlopen("/System/Library/Frameworks/Security.framework/Security", RTLD_NOW),
          let sym = dlsym(h, "SecTranslocateCreateOriginalPathForURL") else { return }
    typealias Fn = @convention(c) (CFURL, UnsafeMutablePointer<Unmanaged<CFError>?>?) -> Unmanaged<CFURL>?
    guard let orig = unsafeBitCast(sym, to: Fn.self)(me as CFURL, nil)?.takeRetainedValue() as URL?,
          !orig.path.hasPrefix("/Volumes/") else { return }
    let x = Process()
    x.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
    x.arguments = ["-dr", "com.apple.quarantine", orig.path]
    do { try x.run() } catch { return }
    x.waitUntilExit()
    guard x.terminationStatus == 0 else { return }   // 去不掉就在临时位置照常跑，引导会提示
    let o = Process()
    o.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    o.arguments = ["-n", "--env", "JARVIS_RELAUNCHED=1", orig.path]
    try? o.run(); o.waitUntilExit()
    exit(0)
}
