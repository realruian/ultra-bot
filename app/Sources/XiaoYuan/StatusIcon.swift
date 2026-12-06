// 菜单栏状态图标：和 App 图标同一双眼睛（两根竖着的圆角条，比例照 scripts/make-icon.swift：眼宽 118、高 250、间距 150）。
// 模板图，跟着菜单栏浅色 / 深色自动变色。待机 = 两根竖条；通话中 = 眼睛变矮（在说话）；出问题 = 右下角多一个小圆点。

import AppKit

enum StatusIcon {
    enum State { case idle, inCall, problem }

    private static var cache: [State: NSImage] = [:]

    static func image(_ s: State) -> NSImage {
        if let img = cache[s] { return img }
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            let eyeW: CGFloat = 3.4
            let eyeH: CGFloat = s == .inCall ? 4.6 : 7.2      // 118:250 ≈ 1:2.1
            let gap: CGFloat = 4.3                            // 150:118 ≈ 1.27
            let cx = size.width / 2, cy = size.height / 2 + (s == .problem ? 1.6 : 0)
            NSColor.black.setFill()
            for x in [cx - gap / 2 - eyeW, cx + gap / 2] {
                NSBezierPath(roundedRect: NSRect(x: x, y: cy - eyeH / 2, width: eyeW, height: eyeH),
                             xRadius: eyeW / 2, yRadius: eyeW / 2).fill()
            }
            if s == .problem {
                NSBezierPath(ovalIn: NSRect(x: size.width - 4.2, y: 0.4, width: 3.8, height: 3.8)).fill()
            }
            return true
        }
        img.isTemplate = true
        cache[s] = img
        return img
    }
}
