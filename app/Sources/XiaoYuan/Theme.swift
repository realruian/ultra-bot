// 视觉规范在 SwiftUI 里的写法：颜色 C、间距 Space、圆角 Radius、浮层 .floating()、动效 Motion、字号阶梯（文件末尾）。
// 新界面只用这里的名字，不写新数字。

import AppKit
import CoreText
import SwiftUI

enum C {
    static func hex(_ v: UInt32) -> Color {
        Color(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
    private static func ns(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((v >> 16) & 0xff) / 255, green: CGFloat((v >> 8) & 0xff) / 255, blue: CGFloat(v & 0xff) / 255, alpha: 1)
    }
    /// 浅色 / 深色各一个值，跟着窗口外观走
    static func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { ap in ap.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? ns(dark) : ns(light) })
    }
    // 2026-11-30 v4：白 / 黑两套，中性灰不带黄；侧栏和内容区拉开深浅。小样 design/总览视觉参考/总览方案-v4.html
    static let bg = dyn(0xFAFAFA, 0x0A0A0A)        // 内容区
    static let side = dyn(0xECECEC, 0x161616)      // 侧栏
    static let tray = dyn(0xF2F2F2, 0x121212)      // 多层卡外面的灰托盘
    static let card = dyn(0xFFFFFF, 0x181818)
    static let cardEdge = dyn(0xE4E4E4, 0x222222)  // 卡片 1px 细边
    static let fg = dyn(0x111111, 0xF0F0F0)
    static let fg2 = dyn(0x636363, 0xA6A6A6)
    static let fg3 = dyn(0xB3B3B3, 0x666666)
    static let ink = dyn(0xFFFFFF, 0x0A0A0A)       // 主按钮、选中（fg 底）上的字
    static let line = dyn(0xEDEDED, 0x222222)      // 卡片里的分隔线
    static let sideLine = dyn(0xE0E0E0, 0x1F1F1F)  // 侧栏右边线、左下角上面那条线
    static let fill = dyn(0xF0F0F0, 0x1C1C1C)
    static let fill2 = dyn(0xE4E4E4, 0x2A2A2A)
    static let hover = dyn(0xE6E6E6, 0x1F1F1F)
    static let groove = dyn(0xE6E6E6, 0x1C1C1C)    // 搜索框、分段控件底槽
    static let navOn = dyn(0xFFFFFF, 0x262626)     // 侧栏选中行
    static let field = dyn(0xFFFFFF, 0x1E1E1E)     // 输入框、次要按钮、日期标签的底（配 1px cardEdge 边）
    static let fieldEdge = dyn(0xDADADA, 0x2C2C2C)
    // 图表
    static let chart = dyn(0x151515, 0xECECEC)     // 主数据
    static let chartMid = dyn(0xBDBDBD, 0x4A4A4A)  // 次数据（没接通、上一期）
    static let cell = dyn(0xF0F0F0, 0x2A2A2A)      // 空格子、还没到的时间
    static let now = dyn(0xFF6A1A, 0xFF7A2E)       // 只点“现在”
    // 状态
    static let ok = dyn(0x1F9D55, 0x3DDC84)
    static let online = ok
    static let okSoft = dyn(0xEAF6EF, 0x12261A)
    static let danger = dyn(0xE5484D, 0xFF5A55)
    static let dangerSoft = dyn(0xFDEDED, 0x2A1414)
    static let warn = now
    static let warnSoft = dyn(0xFFF1E8, 0x2A1A10)
}

/// 外观：跟随系统 / 浅色 / 深色（设置页可改）
enum Appearance: String, CaseIterable {
    case system, light, dark
    var title: String { switch self { case .system: "自动"; case .light: "浅色"; case .dark: "深色" } }
    static var current: Appearance { Appearance(rawValue: UserDefaults.standard.string(forKey: "appearance") ?? "") ?? .system }
    @MainActor static func apply(_ a: Appearance? = nil) {
        let a = a ?? current
        UserDefaults.standard.set(a.rawValue, forKey: "appearance")
        NSApp.appearance = a == .system ? nil : NSAppearance(named: a == .dark ? .darkAqua : .aqua)
    }
}

/// 小圆点：在线绿、离线灰、出问题红
struct Dot: View {
    var color: Color = C.fg3
    var size: CGFloat = 6
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

/// 设备头像：黑底两只白眼（和板子上 Grok Bot 一样）；离线时眼睛是一条线；方屏是圆角方块。深色外观下加一圈细边
struct DevAvatar: View {
    let kind: String
    let online: Bool
    let size: CGFloat
    var state: String? = nil   // 设备真实表情的状态（Face.names）；不给 = 在线待机脸、离线睡觉脸

    var body: some View {
        ZStack {
            if kind == "stackchan" {
                RoundedRectangle(cornerRadius: size * 0.2, style: .continuous).fill(Color.black)
                    .overlay(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous).strokeBorder(C.cardEdge, lineWidth: 1))
                    .frame(height: size * 0.82)
            } else if kind == "square" {
                RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).fill(Color.black)
                    .overlay(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous).strokeBorder(C.cardEdge, lineWidth: 1))
            } else {
                Circle().fill(Color.black).overlay(Circle().strokeBorder(C.cardEdge, lineWidth: 1))
            }
            // 12-03：眼睛换成设备上真实的样子（Face.swift），不再自己画两条竖条
            FaceEyes(state: state ?? (online ? "idle" : "sleeping")).frame(width: size, height: size)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

}

/// 页面里的按钮：large 档（高 28、左右 14、13pt 常规），灰底胶囊；primary 黑底白字；danger 红字浅红底
struct PillButton: View {
    enum Kind { case normal, primary, danger }
    let title: String
    var kind: Kind = .normal
    var height: CGFloat = Ctl.h
    var hPad: CGFloat = 14
    var disabled = false
    let action: () -> Void

    var body: some View {
        let key = "pill-\(title)"
        let hot = !disabled && PanelStore.shared.hover == key   // 悬停：次要按钮底色深一档，主按钮略淡（原来放上去像死的）
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(kind == .primary ? C.ink : kind == .danger ? C.danger : C.fg)
                .padding(.horizontal, hPad)
                .frame(height: height)
                .background(Capsule().fill(kind == .primary ? C.fg : kind == .danger ? C.dangerSoft : (hot ? C.hover : C.field)))
                .overlay(Capsule().strokeBorder(kind == .normal ? C.fieldEdge : .clear, lineWidth: 1))
                .opacity(hot && kind != .normal ? 0.86 : 1)
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .opacity(disabled ? 0.35 : 1)
        .disabled(disabled)
        .animation(Motion.hover, value: hot)
        .hoverKey(key)
    }
}

extension View {
    /// 悬停记在 PanelStore.hover（没有 @State）。同一时刻只有一个控件在鼠标下，key 不重复就行
    @MainActor func hoverKey(_ key: String) -> some View {
        onHover { on in
            let s = PanelStore.shared
            if on { s.hover = key } else if s.hover == key { s.hover = nil }
        }
    }
}

/// 分段控件：胶囊底槽，选中段 fg 底，总高 Ctl.h（段高 Ctl.h - 4），12 号字
struct Segmented: View {
    let items: [(String, String)]   // (值, 文字)
    let selection: String
    let onSelect: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { it in
                let on = it.0 == selection
                let key = "seg-\(items.map(\.0).joined(separator: ","))-\(it.0)"
                let hot = !on && PanelStore.shared.hover == key
                // 每一段是 Button（DESIGN：可点的用 Button）：有按下反馈、能用 Tab 选到。原来是 onTapGesture
                Button { onSelect(it.0) } label: {
                    Text(it.1)
                        .font(.system(size: 12))
                        .foregroundStyle(on ? C.ink : hot ? C.fg : C.fg2)
                        .padding(.horizontal, 12)
                        .frame(height: Ctl.h - 4)
                        .background { if on { Capsule().fill(C.fg) } else if hot { Capsule().fill(C.hover) } }   // 选中靠颜色区分，不用投影
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressScale())
                .animation(Motion.hover, value: hot)
                .hoverKey(key)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(C.field))
        .overlay(Capsule().strokeBorder(C.fieldEdge, lineWidth: 1))
    }
}

/// 页面标题（Title1 22 粗）+ 副标题（13 灰）
struct PageHead: View {
    let title: String
    let sub: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 22, weight: .medium)).foregroundStyle(C.fg)   // 页面标题 22 中等（和总览问候同一档）
            if !sub.isEmpty { Text(sub).font(.system(size: 13)).foregroundStyle(C.fg2) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 小节标题（Headline 13 粗）+ 说明（12 灰），下面 8
struct SecHead: View {
    let title: String
    var sub: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(C.fg)   // 13 中等：原生 Headline（粗体）在整体变轻后太重
            if let sub { Text(sub).font(.system(size: 12)).foregroundStyle(C.fg2) }
        }
        .padding(.bottom, Space.m)   // 小标题 → 卡片 12
        .padding(.top, Space.xl + Space.s)   // 上一张卡 → 小标题 32
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// 像「系统设置」的分组列表：白卡圆角 12；行里的字和分隔线离卡边 Lay.headX（22，和同页多层卡的字同一条线）
struct GroupCard<Content: View>: View {
    @ViewBuilder let content: Content
    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                    if i > 0 { Rectangle().fill(C.line).frame(height: 1).padding(.horizontal, Lay.headX) }
                    row
                }
            }
        }
        .background(RoundedRectangle(cornerRadius: Radius.tray, style: .continuous).fill(C.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.tray, style: .continuous).strokeBorder(C.cardEdge, lineWidth: 1))
    }
}

/// 名字 — 数值 一行（高 48，左右 22，名字 13、数值 13 灰）
struct KVRow: View {
    let key: String
    let value: String
    var body: some View {
        HStack(spacing: 20) {
            Text(key).font(.system(size: 13)).foregroundStyle(C.fg)
            Spacer(minLength: 12)
            Text(value).font(.system(size: 13).monospacedDigit()).foregroundStyle(C.fg2)
                .multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .padding(.horizontal, Lay.headX).padding(.vertical, Space.m)   // 字离卡边 = Lay.headX（和多层卡对齐）；一行 = Lay.listRow（和卡里列表同高）
        .frame(minHeight: Lay.listRow)
    }
}

/// 侧栏图标：原来网页用的那套（侧栏图标不改，DESIGN.md），SVG 放在 App 的 Resources/icons，按模板图上色
enum Icons {
    private static var cache: [String: NSImage] = [:]
    static func image(_ name: String) -> Image {
        if let img = cache[name] { return Image(nsImage: img) }
        let url = Bundle.main.resourceURL?.appending(path: "icons/\(name).svg")
            ?? URL(fileURLWithPath: "/nonexistent")
        let img = NSImage(contentsOf: url) ?? NSImage(size: NSSize(width: 18, height: 18))
        img.isTemplate = true
        cache[name] = img
        return Image(nsImage: img)
    }
}

/// 左上角「Jarvis」字标：Sora ExtraBold（2026-11-30 用户选的，SIL OFL 开源字体，文件在 Resources/fonts）
enum Wordmark {
    private static var registered = false
    static func font(size: CGFloat) -> Font {
        if !registered {
            registered = true
            if let url = Bundle.main.resourceURL?.appending(path: "fonts/Sora.ttf") {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
        // 可变字体：wght 轴设到 800（ExtraBold）
        let wght = 0x7767_6874   // 'wght'
        let desc = CTFontDescriptorCreateWithAttributes([
            kCTFontFamilyNameAttribute: "Sora",
            kCTFontVariationAttribute: [wght: 800],
        ] as CFDictionary)
        let ct = CTFontCreateWithFontDescriptor(desc, size, nil)
        if (CTFontCopyFamilyName(ct) as String) != "Sora" { return .system(size: size, weight: .heavy) }
        return Font(ct)
    }
}

/// 开关：36×16（原生尺寸），打开黑底（和原来网页一样，DESIGN.md）
struct BlackSwitch: View {
    let isOn: Bool
    let label: String
    let onChange: (Bool) -> Void
    var body: some View {
        Button { onChange(!isOn) } label: {
            ZStack(alignment: isOn ? .trailing : .leading) {
                Capsule().fill(isOn ? C.fg : C.fieldEdge)   // 12-05：关着的槽原来 fill2（E4），白卡上看不清，深一档
                Circle().fill(isOn ? C.ink : C.dyn(0xFFFFFF, 0xD8D8D8)).overlay(Circle().strokeBorder(isOn ? .clear : C.fieldEdge, lineWidth: 0.5)).frame(width: 14, height: 14).padding(1)
            }
            .frame(width: 36, height: 16)          // 原生开关尺寸
            .animation(Motion.press, value: isOn)
            .padding(.horizontal, 10).padding(.vertical, 12).contentShape(Rectangle()).padding(.horizontal, -10).padding(.vertical, -12)   // 点击范围 56×40
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? "开" : "关")
    }
}

/// 设置行：标题 13 + 说明 11 灰，右边控件
struct SettingRow<Control: View>: View {
    let title: String
    var desc: String? = nil
    var warn: String? = nil      // 这一项没生效的原因（红字，在说明下面）
    @ViewBuilder let control: Control
    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13)).foregroundStyle(C.fg)
                if let desc, !desc.isEmpty { Text(desc).font(.system(size: 11)).foregroundStyle(C.fg2) }
                if let warn, !warn.isEmpty { Text(warn).font(.system(size: 11)).foregroundStyle(C.danger).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 12)
            control
        }
        .padding(.horizontal, Lay.headX).padding(.vertical, Space.m)   // 字离卡边 = Lay.headX（和多层卡对齐）；一行 = Lay.listRow（和卡里列表同高）
        .frame(minHeight: Lay.listRow)
    }
}

/// 下拉（灰底圆角 8，高 28）
struct PopupMenu: View {
    let current: String
    let options: [(String, () -> Void)]
    var width: CGFloat = 190
    var body: some View {
        Menu {
            ForEach(Array(options.enumerated()), id: \.offset) { _, o in Button(o.0, action: o.1) }
        } label: {
            HStack(spacing: 8) {
                Text(current).font(.system(size: 13)).foregroundStyle(C.fg)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .medium)).foregroundStyle(C.fg2)
            }
            .padding(.leading, 12).padding(.trailing, 10)
            .frame(width: width, height: Ctl.h)   // 和按钮、分段控件同高
            .background(Capsule().fill(PanelStore.shared.hover == "pop-\(options.map(\.0).joined())" ? C.hover : C.field))
            .overlay(Capsule().strokeBorder(C.fieldEdge, lineWidth: 1))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .hoverKey("pop-\(options.map(\.0).joined())")
        .animation(Motion.hover, value: PanelStore.shared.hover)
    }
}

/// 按下缩到 0.96：页面按钮、表情按钮、「进入」（make-interfaces-feel-better 第 12 条）
struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

/// 列表行（侧栏、菜单、左下角）：按下底色深一档，不缩放，免得整行跳
struct RowPress: ButtonStyle {
    var radius: CGFloat = 8
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(C.fg.opacity(configuration.isPressed ? 0.06 : 0)))   // 原来叠白色，浅色外观下按了看不出来
    }
}

/// 大数字字体：Space Mono（2026-11-30 用户选的，SIL OFL，文件在 Resources/fonts）
enum NumFont {
    private static var registered = false
    /// 注册字体。App 里在包的 Resources/fonts；直接跑编译产物（snapshot 调试命令）时包里没有，退到当前目录的 Resources/fonts，
    /// 否则离屏渲染会悄悄换成系统等宽字，量出来的对齐全是错的
    private static func ct(_ size: CGFloat) -> CTFont? {
        if !registered {
            registered = true
            let dirs = [Bundle.main.resourceURL, URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: "Resources")]
            for d in dirs.compactMap({ $0 }) {
                let url = d.appending(path: "fonts/SpaceMono-Regular.ttf")
                if FileManager.default.fileExists(atPath: url.path) { CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil); break }
            }
        }
        let f = CTFontCreateWithName("SpaceMono-Regular" as CFString, size, nil)
        return (CTFontCopyFamilyName(f) as String) == "Space Mono" ? f : nil
    }
    static func font(size: CGFloat) -> Font {
        ct(size).map { Font($0) } ?? .system(size: size, design: .monospaced)
    }
    /// 等宽字里小数点也占一整格，“0.7”的点两边各空出约 11（数字之间只有约 3）。
    /// 把点左右各收掉“点的侧边空白 − 数字的侧边空白”，让点和数字的间隙跟数字之间一样
    static func dotTighten(_ size: CGFloat) -> CGFloat {
        guard let f = ct(size) else { return 0 }
        func sideBearing(_ ch: Character) -> CGFloat {
            var u = Array(String(ch).utf16), g = [CGGlyph](repeating: 0, count: 1)
            CTFontGetGlyphsForCharacters(f, &u, &g, 1)
            return CTFontGetBoundingRectsForGlyphs(f, .horizontal, &g, nil, 1).minX
        }
        return max(0, sideBearing(".") - sideBearing("0"))
    }
    /// 大数字：整体字距 kerning，小数点两边按 dotTighten 收紧
    static func number(_ s: String, size: CGFloat, kerning: CGFloat) -> Text {
        guard let i = s.firstIndex(of: "."), i != s.startIndex else { return Text(s).font(font(size: size)).kerning(kerning) }
        let t = dotTighten(size), head = s[..<i], tail = s[s.index(after: i)...]
        return (Text(String(head.dropLast())).kerning(kerning)
              + Text(String(head.last!)).kerning(kerning - t)     // 点左边
              + Text(".").kerning(kerning - t)                     // 点右边
              + Text(String(tail)).kerning(kerning))
            .font(font(size: size))
    }
    /// 数字的字高、基线到字框底的距离：从字体本身读，不写死（换字体、换字号都跟着变）
    static func capHeight(_ size: CGFloat) -> CGFloat { ct(size).map { CTFontGetCapHeight($0) } ?? size * 0.7 }
    static func descent(_ size: CGFloat) -> CGFloat { ct(size).map { CTFontGetDescent($0) + CTFontGetLeading($0) } ?? size * 0.24 }
}

// MARK: 设计规则（2026-11-30 统一：间距、圆角、层级、动效）
// 依据本机 skill：macos-app-design（4pt 间距刻度）、make-interfaces-feel-better（同心圆角）、
// interface-design（层级轻、只用一种手法；深色只留细描边）、animate / review-animations（时长、曲线、减少动态效果）。

/// 间距：4pt 刻度，只用这几档
enum Space {
    static let xs: CGFloat = 4     // 图标和字、行内
    static let s: CGFloat = 8      // 小间隙、列表行内
    static let m: CGFloat = 12     // 卡片之间、卡片内边距
    static let l: CGFloat = 16     // 区块内
    static let xl: CGFloat = 24    // 区块之间
    static let page: CGFloat = 40  // 页面左右、底部边距（12-03 晚整体上调一档：32 → 40）
    static let pageTop: CGFloat = 66   // 页面 / 侧栏内容顶部 = 系统工具栏安全区（macOS 27 本机实测 66，见 WindowChrome）
    static let toolbarRow: CGFloat = 52   // 工具栏那一行，红黄绿垂直居中在 26；这一行只放文字（点击归系统：双击缩放、拖动窗口）
}

/// 圆角：容器圆角矩形（外 = 内 + 间距），交互控件全圆角（Capsule）
/// 控件高度两档（12-03 晚统一）：单独放在一行里的按钮、分段、下拉、输入框 28；列表行里的小按钮 24
enum Ctl {
    static let h: CGFloat = 28
    static let small: CGFloat = 24
}

enum Radius {
    static let tray: CGFloat = 12      // 灰托盘、分组卡、浮层（菜单、问题条）
    static let card: CGFloat = 8       // 托盘里的白卡、提示框、侧栏行
    static let item: CGFloat = 6       // 菜单里的一行、小方块（= 菜单 12 - 内边距 6）
    static let tiny: CGFloat = 2       // 图例小方块
}

/// 层级：只用一种手法——浮在上面的东西（菜单、提示框、问题条）才有投影；卡片只靠细描边分层
extension View {
    /// 浮层：浅色 = 细描边 + 两层很淡的投影；深色 = 只留细描边（投影在深色上看不出来，只会显脏）
    func floating(radius: CGFloat = Radius.tray) -> some View {
        modifier(Floating(radius: radius))
    }
}

private struct Floating: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        let dark = scheme == .dark
        content
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(C.card))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(dark ? Color.white.opacity(0.1) : Color.black.opacity(0.08), lineWidth: 1))
            .compositingGroup()   // 先合成再投影：不然里面每个控件都各投一层影
            .shadow(color: .black.opacity(dark ? 0 : 0.06), radius: 2, y: 1)
            .shadow(color: .black.opacity(dark ? 0 : 0.08), radius: 12, y: 6)
    }
}

/// 动效：快、ease-out、能被打断；悬停 / 按下几乎没有动画，菜单从触发处弹出，切换用快速弹簧
enum Motion {
    /// 进入、交互的 ease-out 曲线（cubic-bezier(0.23, 1, 0.32, 1)）
    static func out(_ d: Double) -> Animation { .timingCurve(0.23, 1, 0.32, 1, duration: d) }
    static let hover = Animation.easeOut(duration: 0.1)          // 悬停、按下：每天上百次，几乎感觉不到
    static let press = out(0.12)
    static let popover = out(0.18)                                // 菜单、提示框
    static let swap = Animation.snappy(duration: 0.25)            // 换页、切换数据段、数字变化
    static let enter = out(0.26)                                  // 总览首次入场（一次；最后一块约 0.5 秒内到位）
    static let stagger = 0.035                                    // 入场错开 35ms
}

/// 入场：只在 App 这次运行第一次打开总览时做一次，按 index 错开；「减少动态效果」打开时只淡入
struct EnterIn: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        let on = PanelStore.shared.introShown
        content
            .opacity(on ? 1 : 0)
            .offset(y: on || reduce ? 0 : 8)
            .animation(Motion.enter.delay(Double(index) * Motion.stagger), value: on)
    }
}

extension View {
    func enterIn(_ i: Int) -> some View { modifier(EnterIn(index: i)) }
}

// 字号阶梯（2026-11-30 统一，只用这几档）：
//   48       Space Mono 大数字（数字卡，Lay.kpiNum）
//   26       Jarvis 字标（Sora ExtraBold）
//   22 中等  页面标题、总览问候
//   13 中等  小节标题、卡内强调；13 常规 正文、列表、按钮
//   12       标签、说明、托盘标题
//   11       次要信息、表头、侧栏分组名
//   10 等宽  英文装饰小字、坐标轴
// 字重只有常规、中等两档（字标除外）。

/// 首次引导（12-06 重做，参考 2026 年 ChatGPT / Cursor / Gemini 桌面 App）：整窗、居中一栏、设备原表情当主角。只给引导用
enum Onb {
    static let compactBelow: CGFloat = 700
    static let navigationWidth: CGFloat = 100
    static let col: CGFloat = 440        // 内容栏宽
    static let face: CGFloat = 148       // 主角表情直径（窗口矮时按高度缩，最小 faceMin）
    static let faceMin: CGFloat = 88
    static let title: CGFloat = 32       // 大标题字号（中等）。只给引导，别的页面仍是 22
    static let compactTitle: CGFloat = 26   // 矮窗口给连接和排查步骤留出空间
    static let cta: CGFloat = 40         // 主按钮高
    static let ctaPad: CGFloat = 32      // 主按钮左右内边距
    static let row: CGFloat = 52         // 清单行高
    static let tile: CGFloat = 28        // 行首图标块
}

/// 空状态（12-06 统一）：一行 12 号灰字，居中。「无… / 正在… / 无法…」都用它，不再各页自己写字号和底
/// bare = 已经在卡里（只画字，撑满给的地方）；否则自己画一张白底细边卡，最矮 88
struct EmptyNote: View {
    let text: String
    var bare = false
    var minH: CGFloat = 88
    var danger = false
    var body: some View {
        let t = Text(text).font(.system(size: 12)).foregroundStyle(danger ? C.danger : C.fg2)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: minH)
        if bare {
            t
        } else {
            t.background(RoundedRectangle(cornerRadius: Radius.tray, style: .continuous).fill(C.card))
                .overlay(RoundedRectangle(cornerRadius: Radius.tray, style: .continuous).strokeBorder(C.cardEdge, lineWidth: 1))
        }
    }
}
