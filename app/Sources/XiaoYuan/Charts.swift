// 总览的图表和多层卡片（2026-11-30 v6：统一栅格和骨架）。
// 一套骨架：名字在灰托盘标题栏，白卡只放内容，底栏一句结论。
// 四张小图一把格子：同宽、同根数、同间距的 3 宽圆头竖条，高 = 大数字字高。
// 两张大图一个绘图框：左槽 plotL、顶 plotTop、横轴带 axisH，零线在框底。
// 颜色只有 chart / chartMid / cell；橙 = 时间轴上最新的一格；红 = 出问题 / 超过 3 秒。

import SwiftUI

// MARK: 尺寸（总览所有卡共用）
// 托盘内边距 4 + 白卡内边距 14 → 标题栏、底栏、白卡里的文字都在离托盘左边 18 的同一条线上
// 圆角同心：托盘 12 = 白卡 8 + 间距 4

enum Lay {
    static let trayPad: CGFloat = 4
    static let inPad: CGFloat = 18   // 12-03 晚上调一档（原 14）
    static let headX: CGFloat = trayPad + inPad   // 22
    static let gap: CGFloat = 16      // 卡片之间（原 12）
    static let headH: CGFloat = 32       // 托盘标题栏（原 26）
    static let footH: CGFloat = 28       // 托盘底栏（原 22）

    // 数字卡：白卡里左右 14（和标题、底栏同一条线）、上下 20（48 号数字需要透气）；右边小图和数字同高、顶底对齐。
    // 字高和基线位置从字体读（NumFont），不写死
    static let kpiNum: CGFloat = 48
    static let kpiPadV: CGFloat = 24
    static let factNum: CGFloat = 28   // 次一级的数字（设备卡右边那几个）：Space Mono 28
    static let kpiCap: CGFloat = NumFont.capHeight(kpiNum).rounded()   // 数字字高（Space Mono 48 ≈ 34）
    static let numDescent: CGFloat = NumFont.descent(kpiNum)           // 基线到字框底
    static let numInkX: CGFloat = 2.5    // 字框左边到字的左边
    static let kpiNumW: CGFloat = 104    // 数字 + 单位的定宽（三位数 + 一个字），四张小图因此同宽
    static let kpiStroke: CGFloat = 3
    static let kpiPitch: CGFloat = 5     // 竖条中心距
    static let kpiStub: CGFloat = 8      // “没有”：短条
    static let kpiMinBar: CGFloat = 14   // “有”：最矮也比短条高一截
    static var kpiH: CGFloat { trayPad * 2 + headH + footH + kpiPadV * 2 + kpiCap }
    static func kpiChartW(_ n: Int) -> CGFloat { CGFloat(n - 1) * kpiPitch + kpiStroke }
    /// 这一排小图画几根：卡够宽 24 根，不够就四张一起并成 12 根，再不够 8 根（24 能整除）。
    /// 12-05：默认窗口 1180 时一列 203，放 12 根要 208，卡片被撑宽、整排比下面的卡宽出约 15pt、竖缝错开，所以加 8 根这一档
    static func kpiBars(cardWidth: CGFloat) -> Int {
        let room = cardWidth - trayPad * 2 - inPad * 2 - kpiNumW - Space.m
        return [24, 12].first { room >= kpiChartW($0) } ?? 8
    }

    // 大图卡：第一行（图例 / 分段控件）26，下面是绘图框
    static let bigH: CGFloat = 340
    static let rowH: CGFloat = 26
    static let plotL: CGFloat = 20       // 纵轴数字槽：两位数右对齐后左边正好贴内容左缘
    static let plotTop: CGFloat = 5
    static let axisH: CGFloat = 20
    static let cellGap: CGFloat = 4

    // 列表卡（设备 / 最近事件）：同一个表头高、同一个行高，卡高按行数算
    static let listHead: CGFloat = 36
    static let listRow: CGFloat = 48
    static func listH(rows: Int) -> CGFloat { trayPad * 2 + headH + footH + listHead + CGFloat(rows) * (listRow + 1) }

    static let trayR = Radius.tray
    static let cardR = Radius.card
}

struct Tray<Content: View, Trailing: View>: View {
    var title: String? = nil
    var foot: (String, Text)? = nil
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            if let title {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1)
                    Spacer(minLength: 8)
                    trailing
                }
                .padding(.horizontal, Lay.headX - Lay.trayPad)
                .frame(height: Lay.headH)
            }
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: Lay.cardR, style: .continuous).fill(C.card))
                .overlay(RoundedRectangle(cornerRadius: Lay.cardR, style: .continuous).strokeBorder(C.cardEdge, lineWidth: 1))
            if let foot {
                HStack(alignment: .firstTextBaseline) {
                    Text(foot.0).lineLimit(1)
                    Spacer(minLength: 8)
                    foot.1.lineLimit(1)
                }
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(C.fg2)
                .padding(.horizontal, Lay.headX - Lay.trayPad)
                .frame(height: Lay.footH)
            }
        }
        .padding(Lay.trayPad)
        .background(RoundedRectangle(cornerRadius: Lay.trayR, style: .continuous).fill(C.tray))
        .overlay(RoundedRectangle(cornerRadius: Lay.trayR, style: .continuous).strokeBorder(C.cardEdge, lineWidth: 1))
    }
}

extension Tray where Trailing == EmptyView {
    init(title: String? = nil, foot: (String, Text)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.foot = foot; self.trailing = EmptyView(); self.content = content()
    }
}

/// 状态胶囊：四种都是“浅色底、无边”。正常（绿）、出问题（红）、已自动修好（橙）、其他（灰）
struct Pill: View {
    enum Kind { case ok, bad, warn, plain }
    let text: String
    var kind: Kind = .plain
    var body: some View {
        let (fg, bg): (Color, Color) = switch kind {
        case .ok: (C.ok, C.okSoft)
        case .bad: (C.danger, C.dangerSoft)
        case .warn: (C.now, C.warnSoft)
        case .plain: (C.fg2, C.cell)
        }
        HStack(spacing: 5) {
            Circle().fill(kind == .plain ? C.fg3 : fg).frame(width: 6, height: 6)
            Text(text).font(.system(size: 11)).foregroundStyle(fg).lineLimit(1)
        }
        .padding(.horizontal, 9).frame(height: 20)
        .background(Capsule().fill(bg))
        .fixedSize()
    }
}

// MARK: 小图（数字卡右边）
// 一把格子：n 根（24 或 12，一排四张相同）、中心距 kpiPitch、宽 kpiStroke 的圆头竖条；框高 = 数字字高。
// 只有两种高度语义：有数 = 按比例的条（最矮 kpiMinBar），没有 = kpiStub 短条（过去灰、还没到更浅）。

private func kpiTick(_ ctx: GraphicsContext, _ i: Int, h: CGFloat, H: CGFloat, color: Color) {
    let r = Lay.kpiStroke / 2, x = r + CGFloat(i) * Lay.kpiPitch
    var p = Path(); p.move(to: CGPoint(x: x, y: H - r)); p.addLine(to: CGPoint(x: x, y: H - r - max(0.01, h - 2 * r)))
    ctx.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: Lay.kpiStroke, lineCap: .round))
}
/// 24 小时的数并成 n 根（n = 12 时两小时一根）
private func kpiFold(_ v: [Int], _ n: Int) -> [Int] {
    guard n < v.count else { return v }
    let k = v.count / n
    return (0..<n).map { i in v[(i * k)..<min(v.count, (i + 1) * k)].reduce(0, +) }
}

/// 每小时一根：高度 = 次数。今天叫醒用深色（现在那根橙），今天出问题用红色（现在没出问题时短条橙）
struct HourBars: View {
    let values: [Int]     // 24 个小时
    let now: Int
    let n: Int
    var color: Color = C.chart
    var nowTintsBar = true   // 现在那根有数时要不要变橙（红色的问题条不变）
    var body: some View {
        Canvas { ctx, sz in
            let vals = kpiFold(values, n), nowI = now * n / max(1, values.count)
            let mx = CGFloat(max(1, vals.max() ?? 1))
            for (i, v) in vals.enumerated() {
                let future = i > nowI
                let h = v == 0 || future ? Lay.kpiStub : max(Lay.kpiMinBar, CGFloat(v) / mx * sz.height)
                let col = future ? C.cell : v == 0 ? (i == nowI ? C.now : C.chartMid) : (i == nowI && nowTintsBar ? C.now : color)
                kpiTick(ctx, i, h: h, H: sz.height, color: col)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 接通率：同一把格子的刻度尺，按比例点亮（亮的满高，没亮的是短条）。不是时间轴，不用橙
struct TickMeter: View {
    let fraction: Double?
    let n: Int
    var body: some View {
        Canvas { ctx, sz in
            // 大于 0 至少亮一根，不到 100% 不全亮
            let lit = fraction.map { f in f <= 0 ? 0 : f >= 1 ? n : min(n - 1, max(1, Int((f * Double(n)).rounded()))) } ?? 0
            for i in 0..<n {
                kpiTick(ctx, i, h: i < lit ? sz.height : Lay.kpiStub, H: sz.height,
                        color: i < lit ? C.chart : fraction == nil ? C.cell : C.chartMid)
            }
        }
        .accessibilityHidden(true)
    }
}

/// 平均接通：最近 n 天每天一根，纵向固定 0–3 秒（和接通速度图同一把尺）。超过 3 秒满高、红；没接通过的天是短条；今天橙
struct DayBars: View {
    let values: [Double?]
    var limit = 3.0
    var body: some View {
        Canvas { ctx, sz in
            let n = values.count
            for (i, v) in values.enumerated() {
                guard let v else { kpiTick(ctx, i, h: Lay.kpiStub, H: sz.height, color: C.chartMid); continue }
                let h = max(Lay.kpiStub + 2, CGFloat(min(1, v / limit)) * sz.height)
                kpiTick(ctx, i, h: h, H: sz.height, color: v > limit ? C.danger : i == n - 1 ? C.now : C.chart)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: 大图

/// 叫醒趋势：方块堆叠柱，固定 8 行，一格代表整数次（unit），纵轴每 2 行标一次。
/// 接通深、没接通浅、空格浅底；现在那一列接通是橙色，没数据时最底下一格淡橙。hover 一列显示提示
struct CellStack: View {
    let bins: [Monitor.Bin]
    let labels: [String]          // 每格的提示标题
    let axis: [(Int, String)]     // 横轴：格子序号 → 文字
    let now: Int                  // 现在所在格
    private var hover: Int? { PanelStore.shared.trendHover }

    static let rows = 8
    /// 一格代表几次：能让 8 格装下最大值的最小“整”数
    static func unit(_ bins: [Monitor.Bin]) -> Int {
        let mx = bins.map { $0.ok + $0.fail }.max() ?? 0
        return [1, 2, 3, 5, 10, 15, 20, 30, 50, 100].first { $0 * rows >= mx } ?? max(1, (mx + rows - 1) / rows)
    }

    var body: some View {
        GeometryReader { g in
            let n = bins.count, rows = Self.rows, unit = Self.unit(bins)
            let sub = max(1, Int((24.0 / Double(n)).rounded()))     // 7 天时每天 3 列，让方块大小差不多
            let cols = n * sub
            let L = Lay.plotL, gap = Lay.cellGap
            let W = g.size.width - L, H = g.size.height - Lay.axisH - Lay.plotTop
            let px = (W + gap) / CGFloat(cols), py = (H + gap) / CGFloat(rows)    // 列距、行距；首列贴左、末列贴右
            let cw = px - gap, ch = py - gap
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in
                    for j in stride(from: 0, through: rows, by: 2) {
                        let y = Lay.plotTop + H - CGFloat(j) * py + (j == 0 ? 0 : gap / 2)
                        ctx.draw(Text("\(j * unit)").font(.system(size: 10, design: .monospaced)).foregroundColor(C.fg3),
                                 at: CGPoint(x: L - 8, y: min(Lay.plotTop + H - 4, max(Lay.plotTop + 4, y))), anchor: .trailing)
                    }
                    for c in 0..<cols {
                        let i = c / sub, b = bins[i], total = b.ok + b.fail
                        // 先定总格数再分给接通 / 没接通，两段加起来不会超
                        let cells = total == 0 ? 0 : min(rows, max(1, Int((Double(total) / Double(unit)).rounded())))
                        let a = b.fail == 0 ? cells : min(cells, Int((Double(b.ok) / Double(unit)).rounded()))
                        for k in 0..<rows {
                            let col: Color = k < a ? (i == now ? C.now : C.chart) : k < cells ? C.chartMid
                                : (i == now && cells == 0 && k == 0) ? C.now.opacity(0.3) : C.cell.opacity(i == hover ? 0.5 : 1)
                            let r = CGRect(x: L + CGFloat(c) * px, y: Lay.plotTop + H - ch - CGFloat(k) * py, width: cw, height: ch)
                            ctx.fill(Path(roundedRect: r, cornerRadius: min(cw, ch) * 0.15, style: .continuous), with: .color(col))
                        }
                    }
                    for (i, t) in axis {
                        let x = L + (CGFloat(i * sub) + CGFloat(sub) / 2) * px - gap / 2
                        ctx.draw(Text(t).font(.system(size: 10, weight: i == now ? .medium : .regular, design: .monospaced))
                                    .foregroundColor(i == now ? C.fg : C.fg3),
                                 at: CGPoint(x: x, y: Lay.plotTop + H + Lay.axisH / 2 + 2), anchor: .center)
                    }
                }
                if let h = hover, h < bins.count {
                    let x = L + CGFloat((h + 1) * sub) * px
                    tip(h).offset(x: min(x + 6, g.size.width - 140), y: 8)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { ph in
                switch ph {
                case .active(let p): let i = Int((p.x - L) / (px * CGFloat(sub))); PanelStore.shared.trendHover = p.x >= L && (0..<n).contains(i) ? i : nil
                case .ended: PanelStore.shared.trendHover = nil
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("叫醒趋势，共 \(bins.reduce(0) { $0 + $1.ok + $1.fail }) 次")
    }

    private func tip(_ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(labels[i]).foregroundStyle(C.fg2).padding(.bottom, 2)
            row("接通", bins[i].ok); row("未接通", bins[i].fail)
        }
        .font(.system(size: 11)).monospacedDigit()
        .padding(.horizontal, 10).padding(.vertical, 7)
        .frame(width: 130, alignment: .leading)
        .floating(radius: Radius.card)
        .allowsHitTesting(false)
    }
    private func row(_ k: String, _ v: Int) -> some View {
        HStack { Text(k).foregroundStyle(C.fg2); Spacer(); Text("\(v)").foregroundStyle(C.fg) }
    }
}

/// 接通速度：最近若干次接通的折线。和趋势图同一个绘图框（左槽、顶、横轴带），纵轴 0 到 3 秒附近，
/// 3 秒是虚线“天花板”；只点两种点：超过 3 秒的红、最后一个橙。横轴是第几次
struct LatencyLine: View {
    let values: [Double]
    var limit = 3.0
    var body: some View {
        Canvas { ctx, sz in
            let L = Lay.plotL, top = Lay.plotTop, H = sz.height - Lay.axisH - top, right = sz.width
            let hi = max(limit, values.max() ?? 0) * 1.05
            let y = { (v: Double) in top + H - CGFloat(v / hi) * H }
            let step = hi <= 4.5 ? 1 : Int((hi / 4).rounded(.up))
            var marks = Array(stride(from: 0, through: Int(hi), by: step)); if !marks.contains(Int(limit)) { marks.append(Int(limit)) }
            for k in marks {
                var g = Path(); g.move(to: CGPoint(x: L, y: y(Double(k)))); g.addLine(to: CGPoint(x: right, y: y(Double(k))))
                let isLimit = Double(k) == limit
                ctx.stroke(g, with: .color(isLimit ? C.fg3 : C.line), style: StrokeStyle(lineWidth: 1, dash: isLimit ? [3, 4] : []))
                ctx.draw(Text("\(k)").font(.system(size: 10, weight: isLimit ? .medium : .regular, design: .monospaced)).foregroundColor(isLimit ? C.fg : C.fg3),
                         at: CGPoint(x: L - 8, y: min(top + H - 4, y(Double(k)))), anchor: .trailing)
            }
            guard values.count >= 2 else {
                ctx.draw(Text("接通 2 次后显示趋势").font(.system(size: 12)).foregroundColor(C.fg2),
                         at: CGPoint(x: L + (right - L) / 2, y: top + H / 2), anchor: .center)
                return
            }
            let r: CGFloat = 4, n = values.count
            let x = { (i: Int) in L + r + CGFloat(i) * (right - L - 2 * r) / CGFloat(n - 1) }
            let pts = values.enumerated().map { i, v in CGPoint(x: x(i), y: y(v)) }
            var p = Path(); p.addLines(pts)
            ctx.stroke(p, with: .color(C.chart), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            for (i, pt) in pts.enumerated() {
                let last = i == n - 1, slow = values[i] > limit
                guard last || slow else { continue }
                let rect = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                ctx.stroke(Path(ellipseIn: rect.insetBy(dx: -1, dy: -1)), with: .color(C.card), lineWidth: 2)
                ctx.fill(Path(ellipseIn: rect), with: .color(slow ? C.danger : C.now))
            }
            // 横轴：第 1 次、中间、最后一次
            for i in Set([0, (n - 1) / 2, n - 1]) {
                ctx.draw(Text("\(i + 1)").font(.system(size: 10, weight: i == n - 1 ? .medium : .regular, design: .monospaced))
                            .foregroundColor(i == n - 1 ? C.fg : C.fg3),
                         at: CGPoint(x: x(i), y: top + H + Lay.axisH / 2 + 2), anchor: .center)
            }
        }
        .accessibilityHidden(true)
    }
}
