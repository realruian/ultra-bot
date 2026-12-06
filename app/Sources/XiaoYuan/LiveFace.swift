// 设备原表情动画（12-06）：直接跑 superbot 固件的 gb_face.cc（Sources/GBFace，原样拷来）+ 同一份 gbface.bin，
// 所以和设备屏幕上一模一样（会动、换状态眨一下眼）。数据不在（没打进 App）时退回静态轮廓 FaceEyes。
// 用法：LiveFace(id: "onboarding", state: "idle", size: 180)。同一个 id 共用一个播放器，换 state 时引擎自己过渡。

import AppKit
import GBFace
import SwiftUI

@MainActor
enum LiveFaceEngine {
    /// 数据常驻内存（引擎只记指针）
    private static var blob: Data?
    static let ready: Bool = {
        let url = Bundle.main.url(forResource: "gbface", withExtension: "bin")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: "../firmware/gbface.bin")   // swift build 直接跑（snapshot）时
        guard let d = try? Data(contentsOf: url) else { return false }
        blob = d
        return blob!.withUnsafeBytes { gbf_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count) } == 1
    }()

    private static let t0 = ProcessInfo.processInfo.systemUptime
    /// 引擎用的时间（秒，从 App 启动算：Float 放不下绝对时间）
    static var now: Float { Float(ProcessInfo.processInfo.systemUptime - t0) }

    final class Player {
        let raw = gbf_new()
        var state = -1
        var buf = [UInt8]()
        deinit { gbf_free(raw) }
    }
    private static var players: [String: Player] = [:]
    static func player(_ id: String) -> Player {
        if let p = players[id] { return p }
        let p = Player(); players[id] = p; return p
    }

    /// 状态名 → 引擎序号（Face.names 就是 gb_face.h S 的顺序）
    static func index(_ name: String) -> Int32 { Int32(Face.names.firstIndex { $0.0 == name } ?? 0) }

    /// 画一帧：px = 像素边长
    static func frame(_ id: String, state: String, px: Int, bg: UInt32, eye: UInt32) -> CGImage? {
        let p = player(id)
        let s = index(state)
        let t = now
        if p.state != Int(s) { gbf_set(p.raw, s, t); p.state = Int(s) }
        let n = px * px * 4
        if p.buf.count != n { p.buf = [UInt8](repeating: 0, count: n) }
        p.buf.withUnsafeMutableBufferPointer { gbf_draw(p.raw, t, Int32(px), $0.baseAddress, bg, eye) }
        guard let prov = CGDataProvider(data: Data(p.buf) as CFData) else { return nil }
        return CGImage(width: px, height: px, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: px * 4,
                       space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: prov, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// 黑球 + 设备原表情（和设备一样：球 = 黑，眼睛 = F2F4F6）
struct LiveFace: View {
    let id: String
    let state: String
    let size: CGFloat
    private var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }   // 不用 @Environment：离屏截图读它会崩

    var body: some View {
        Group {
            if LiveFaceEngine.ready {
                TimelineView(.animation(paused: reduce)) { _ in
                    if let img = LiveFaceEngine.frame(id, state: state, px: Int(size * 2), bg: 0x000000, eye: 0xF2F4F6) {
                        Image(decorative: img, scale: 2).resizable().interpolation(.high)
                    }
                }
            } else {
                ZStack { Color.black; FaceEyes(state: state) }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}
