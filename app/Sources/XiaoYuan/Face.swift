// 设备真实表情（12-03）：StopWatch / superbot 屏幕上的 Grok Bot 客户端头像，每个状态一帧静态轮廓（FaceShapes.swift，
// 由表情数据导出）。App 里所有画「球 + 眼睛」的地方都用它，样子和设备一样、不做动画。
// 配色和设备一样：球 = 底色，眼睛按「白度」在球色和白之间混（gb_face.cc Draw）。

import Foundation
import SwiftUI

enum Face {
    /// 状态 → 中文名，按设备里的顺序（gb_face.h S）
    static let names: [(String, String)] = [
        ("idle", "待机"), ("listening", "在听"), ("thinking", "在想"), ("streaming", "说话"), ("sleeping", "睡觉"),
        ("waking", "醒来"), ("bored", "无聊"), ("drowsy", "犯困"), ("happy", "开心"), ("excited", "兴奋"),
        ("laughing", "大笑"), ("proud", "得意"), ("curious", "好奇"), ("playful", "俏皮"), ("shy", "害羞"),
        ("surprised", "惊讶"), ("suspicious", "怀疑"), ("angry", "生气"), ("confused", "疑惑"), ("sad", "难过"),
        ("scared", "害怕"), ("approving", "赞同"), ("orbit", "转圈"), ("humming", "哼歌"), ("notifying", "通知"),
        ("dragging", "拖动"), ("showcase", "展示"), ("alerting", "警告"), ("failed", "失败"), ("finished", "完成"),
    ]
    static func label(_ s: String) -> String { names.first { $0.0 == s }?.1 ?? s }

    /// 设备此刻在播哪个（照固件 eyes_display.cc DirectGb / EmotionToGb；待机时随机放的动作、轻点、跟手指 App 看不到，按待机算）
    static func state(of d: Dev) -> String {
        guard d.reachable else { return "sleeping" }
        guard d.online else { return "idle" }
        switch d.mode {
        case "connecting", "thinking": return "thinking"
        case "listening": return "listening"
        case "speaking": return fromEmotion(d.emotion)
        default: return "idle"
        }
    }

    static func fromEmotion(_ e: String) -> String {
        switch e {
        case "happy", "relaxed", "delicious": "happy"
        case "laughing", "funny": "laughing"
        case "sad", "crying": "sad"
        case "angry": "angry"
        case "loving", "kissy": "excited"
        case "surprised": "surprised"
        case "shocked": "scared"
        case "thinking": "curious"
        case "sleepy": "bored"
        case "cool", "confident": "proud"
        case "embarrassed": "shy"
        case "confused": "confused"
        case "winking", "silly": "playful"
        default: "streaming"
        }
    }

    struct Shape { let poly: Bool; let white: Double; let alpha: Double; let v: [CGFloat] }
    struct Frame { let ext: CGFloat; let shapes: [Shape] }

    static let frames: [String: Frame] = {
        guard let d = FaceShapes.json.data(using: .utf8),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: [String: Any]] else { return [:] }
        var out: [String: Frame] = [:]
        for (k, v) in o {
            let ss = (v["s"] as? [[NSNumber]] ?? []).map { a in
                Shape(poly: a[0].intValue == 0, white: a[1].doubleValue / 255, alpha: a[2].doubleValue / 255,
                      v: a.dropFirst(3).map { CGFloat($0.doubleValue) })
            }
            out[k] = Frame(ext: CGFloat((v["ext"] as? NSNumber)?.doubleValue ?? 1000), shapes: ss)
        }
        return out
    }()

    /// 在 rect 里画眼睛（球心 = rect 中心，球半径 = rect 半宽）。ball = 球色（混色用）
    static func draw(_ state: String, in ctx: GraphicsContext, rect: CGRect, ball: UInt32) {
        guard let f = frames[state] ?? frames["idle"] else { return }
        let r = min(rect.width, rect.height) / 2
        let k = min(1, 980 / max(1, f.ext)) * r / 1000   // 放不下就整体缩小（和设备一样）
        let ox = rect.midX, oy = rect.midY
        let br = Double(ball >> 16 & 0xFF) / 255, bg = Double(ball >> 8 & 0xFF) / 255, bb = Double(ball & 0xFF) / 255
        for s in f.shapes {
            var p = Path()
            if s.poly {
                stride(from: 0, to: s.v.count - 1, by: 2).forEach { i in
                    let pt = CGPoint(x: ox + s.v[i] * k, y: oy + s.v[i + 1] * k)
                    if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
                }
                p.closeSubpath()
            } else {
                let cx = ox + s.v[0] * k, cy = oy + s.v[1] * k, rr = s.v[2] * k, ri = s.v[3] * k
                p.addEllipse(in: CGRect(x: cx - rr, y: cy - rr, width: rr * 2, height: rr * 2))
                if ri > 0 { p.addEllipse(in: CGRect(x: cx - ri, y: cy - ri, width: ri * 2, height: ri * 2)) }
            }
            let w = s.white
            let c = Color(red: br + (1 - br) * w, green: bg + (1 - bg) * w, blue: bb + (1 - bb) * w).opacity(s.alpha)
            ctx.fill(p, with: .color(c), style: FillStyle(eoFill: !s.poly))
        }
    }
}

/// 只画眼睛（不画球）：叠在球上用
struct FaceEyes: View {
    let state: String
    var ball: UInt32 = 0x000000
    var body: some View {
        Canvas { ctx, size in Face.draw(state, in: ctx, rect: CGRect(origin: .zero, size: size), ball: ball) }
            .accessibilityHidden(true)
    }
}
