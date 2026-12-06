// 画「Jarvis」App 图标：macOS 图标网格（1024 画布，824 圆角方块），黑底 + Jarvis 的两只眼睛
import AppKit
let size: CGFloat = 1024, box: CGFloat = 824, radius: CGFloat = 185
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let rect = NSRect(x: (size - box) / 2, y: (size - box) / 2, width: box, height: box)
let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
NSGradient(starting: NSColor(white: 0.13, alpha: 1), ending: NSColor(white: 0.0, alpha: 1))!.draw(in: shape, angle: -90)
NSColor(white: 1, alpha: 0.08).setStroke(); shape.lineWidth = 4; shape.stroke()
// 两只眼睛：竖着的圆角矩形
let eyeW: CGFloat = 118, eyeH: CGFloat = 250, gap: CGFloat = 150
for dx in [-(gap / 2 + eyeW), gap / 2] {
    let r = NSRect(x: size / 2 + dx, y: size / 2 - eyeH / 2 + 10, width: eyeW, height: eyeH)
    NSColor.white.setFill()
    NSBezierPath(roundedRect: r, xRadius: eyeW / 2, yRadius: eyeW / 2).fill()
}
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
