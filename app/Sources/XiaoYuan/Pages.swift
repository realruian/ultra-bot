// 页面：总览、事件、日志、对话设置、设备。边距、字号等规则见 DESIGN.md（上 48、左右和下 32）。

import AppKit
import SwiftUI

struct PageHost: View {
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        page
            .id(store.page)
            .transition(.opacity)
            .animation(Motion.out(0.16), value: store.page)
    }

    @ViewBuilder private var page: some View {
        switch store.page {
        case .logs:
            LogsPage().pageFrame(scroll: false)   // 和其他页同宽（默认 1240；原来默认 920，窄一截）
        case .overview:
            // 面包屑固定在工具栏那一行（不跟着滚），和红黄绿居中对齐；下面的内容照常在滚动区里
            OverviewPage().pageFrame(maxWidth: 1240)
                .overlay(alignment: .top) { OverviewTopBar.pinned }
        case .chats:
            ChatsPage().pageFrame(maxWidth: 1240)
        case .events:
            EventsPage().pageFrame(maxWidth: 1240)
        case .settings:
            SettingsPage().pageFrame(maxWidth: 1240)
        case .device:
            DevicePage().pageFrame(maxWidth: 1240)   // 和总览同宽、同一套 4 列栅格
        }
    }
}

extension View {
    /// 页面外框：内容居中、最宽 1240（所有页同宽）；上 66、左右和下 Space.page
    /// 所有页面同一套边距：上 48（和侧栏字标同一行）、左右和下 32
    /// 滚动区从工具栏那一行（52）下面开始、在那裁掉：原来内容滚上去会钻到顶部那一行底下，那一行的点击归「拖动窗口」，
    /// 滚上去的「保存」等按钮点了变成拖窗口（12-03 审查）。内容起点不变，仍是 66。
    /// 底部多让出问题条的高度（bottomInset），最后几行能滚出来
    @MainActor @ViewBuilder func pageFrame(scroll: Bool = true, top: CGFloat = Space.pageTop, side: CGFloat = Space.page, maxWidth: CGFloat = 1240) -> some View {
        let bottom = Space.page + PanelStore.shared.bottomInset
        if scroll {
            ScrollView {
                self.padding(.top, top - Space.toolbarRow).padding(.horizontal, side).padding(.bottom, bottom)
                    .frame(maxWidth: maxWidth, alignment: .topLeading)
                    .frame(maxWidth: .infinity, alignment: .top)
            }
            .scrollContentBackground(.hidden)
            .scrollClipDisabled(false)
            .clipped()                       // macOS 的 ScrollView 默认不裁，内容照样画到顶部那一行（12-03 实测）
            .padding(.top, Space.toolbarRow)
        } else {
            self.padding(.top, top).padding(.horizontal, side).padding(.bottom, bottom)
                .frame(maxWidth: maxWidth, alignment: .topLeading)
                .frame(maxWidth: .infinity, alignment: .top)
                .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

// MARK: 总览（2026-11-30 v4：多层卡 + 每个数一种图；小样 design/总览视觉参考/总览方案-v4.html）

struct OverviewPage: View {
    private var store: PanelStore { PanelStore.shared }
    private var app: AppModel { AppModel.shared }

    var body: some View {
        let mon = Monitor.shared
        let t = mon.today, y = mon.yesterday
        let w = store.overviewWidth
        // 整页一套 4 列栅格：数字卡各占 1 列；下面两排的竖缝都落在数字卡的缝上。
        // 宽（内容 ≥ 1040）：趋势 3 + 速度 1、设备 1 + 事件 3；中（≥ 860，默认窗口）：2 + 2；窄：2×2 数字卡，其余一张一行
        let wide = w >= 860
        let col = (w - 3 * Lay.gap) / 4
        let big = w >= 1040 ? 3 : 2
        let bars = Lay.kpiBars(cardWidth: wide ? col : (w - Lay.gap) / 2)
        let devRows = DevicesCard.rowCount, rows = max(5, devRows)   // 并排时两张列表卡同样行数
        VStack(alignment: .leading, spacing: 0) {
            // 量“可用宽度”只用这条 0 高的线：它拿到的是外面给的宽度，不受下面卡片撑开的影响。
            // （以前量整个 VStack，卡片按旧宽度定死了宽，窗口缩小后量出来还是旧值，整页撑出窗口、侧栏被挤出去）
            Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { store.overviewWidth = $0 }
            hello(wide: wide, today: t).padding(.bottom, Space.xl + Space.s).enterIn(1)   // 问候从工具栏下面开始（66），和侧栏字标、其他页标题同一条线
            if Onboarding.paused || !Onboarding.done || store.devices.isEmpty {
                ResumeSetup().padding(.bottom, Lay.gap)
            }
            if !store.snap.pending.isEmpty {
                DeviceRequests(setup: true).padding(.bottom, Lay.gap)
            }
            Group {
                let k = Self.kpiViews(t, y, bars: bars)
                if wide {
                    SpanRow(spans: [1, 1, 1, 1]) { k[0]; k[1]; k[2]; k[3] }.frame(height: Lay.kpiH)
                } else {
                    VStack(spacing: Lay.gap) {
                        HStack(spacing: Lay.gap) { k[0]; k[1] }.frame(height: Lay.kpiH)
                        HStack(spacing: Lay.gap) { k[2]; k[3] }.frame(height: Lay.kpiH)
                    }
                }
            }
            .enterIn(2)
            if wide {
                SpanRow(spans: [big, 4 - big]) {
                    TrendCard()
                    RespCard(today: t, yesterday: y)
                }
                .frame(height: Lay.bigH).padding(.top, Lay.gap).enterIn(3)
                SpanRow(spans: [4 - big, big]) {
                    DevicesCard(rows: rows)
                    RecentEventsCard(rows: rows)
                }
                .frame(height: Lay.listH(rows: rows)).padding(.top, Lay.gap).enterIn(4)
            } else {
                TrendCard().frame(height: Lay.bigH).padding(.top, Lay.gap).enterIn(3)
                RespCard(today: t, yesterday: y).frame(height: Lay.bigH - 40).padding(.top, Lay.gap).enterIn(4)
                DevicesCard(rows: devRows).frame(height: Lay.listH(rows: devRows)).padding(.top, Lay.gap).enterIn(5)
                RecentEventsCard(rows: 5).frame(height: Lay.listH(rows: 5)).padding(.top, Lay.gap).enterIn(6)
            }
        }
        .onAppear { if !store.introShown { DispatchQueue.main.async { store.introShown = true } } }
    }

    // 问候 + 一句状态；右边日期和「全部事件」
    private func hello(wide: Bool, today: Monitor.Today) -> some View {
        HStack(alignment: .center) {
            HStack(spacing: 8) {
                Text(Self.greeting()).foregroundStyle(C.fg)
                Text("·").foregroundStyle(C.fg3)
                status(today)
            }
            .font(.system(size: 22, weight: .medium)).monospacedDigit().lineLimit(1)
            Spacer(minLength: 16)
            if wide {
                Text(Self.dateChip()).font(.system(size: 12)).monospacedDigit().foregroundStyle(C.fg2)   // 只是文字，不做成胶囊（胶囊留给能点的）
            }
            PillButton(title: "全部事件", kind: .primary) { go(.events) }
        }
    }

    @ViewBuilder private func status(_ t: Monitor.Today) -> some View {
        if store.serverOk == false {
            Text("服务器未运行").foregroundStyle(C.danger)
        } else if !app.problems.isEmpty {
            Text(app.problems.count > 1 ? "有 \(app.problems.count) 个问题" : app.problems[0].title).foregroundStyle(C.danger)
        } else if app.isInCall {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                let secs = Monitor.shared.callStartedAt.map { Date().timeIntervalSince1970 - $0 } ?? 0
                Text("通话中 \(EventList.dur(secs, call: true))").foregroundStyle(C.ok)
            }
        } else if t.problems > 0 && !t.problemsFixed {
            // 现在没事，但今天有没自动修好的问题：不说“一切正常”
            Text("今天 \(t.problems) 次问题").foregroundStyle(C.fg2).fontWeight(.regular)
        } else {
            Text("一切正常").foregroundStyle(C.fg2).fontWeight(.regular)
        }
    }

    static func greeting() -> String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 5 ? "夜深了" : h < 11 ? "早上好" : h < 13 ? "中午好" : h < 18 ? "下午好" : "晚上好"
    }
    static func dateChip() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M 月 d 日 EEEE"
        return f.string(from: Date())
    }

    // 第一排：4 个数。底栏句式固定：左 = 对今天的一句补充，右 = 比昨天
    // device 给了就是设备页那一台自己的数（t、y 也要按这台算好传进来）
    static func kpiViews(_ t: Monitor.Today, _ y: Monitor.Today, bars: Int, device: String? = nil) -> [AnyView] {
        let mon = Monitor.shared
        let noY = Text("— 比昨天")
        let hourly = t.wakeHours
        let a = AnyView(KpiCard(label: "今天叫醒", value: "\(t.wakes)", unit: "次", bars: bars,
                foot: ("接通 \(t.connected) · 未接通 \(t.wakes - t.connected)", delta(t.wakes - y.wakes, unit: "", good: nil) + Text(" 比昨天"))) {
            HourBars(values: hourly, now: t.hourNow, n: bars)
        })
        let r7 = mon.rate(days: 7, device: device)
        let rt: Double? = t.wakes > 0 ? Double(t.connected) / Double(t.wakes) : nil
        let ry: Double? = y.wakes > 0 ? Double(y.connected) / Double(y.wakes) : nil
        let b = AnyView(KpiCard(label: "今天接通率", value: rt.map { "\(Int(($0 * 100).rounded()))" } ?? "—", unit: rt == nil ? nil : "%", bars: bars,
                foot: ("近 7 天 " + (r7.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"),
                       (rt != nil && ry != nil) ? delta(Int(((rt! - ry!) * 100).rounded()), unit: "%", good: true) + Text(" 比昨天") : noY)) {
            TickMeter(fraction: rt, n: bars)
        })
        let c = AnyView(KpiCard(label: "平均接通", value: t.avg.map { String(format: "%.1f", $0) } ?? "—", unit: t.avg == nil ? nil : "秒", bars: bars,
                foot: (t.slowest.map { String(format: "最慢 %.1f 秒", $0) } ?? (t.connected > 0 ? "无用时记录" : "今天无接通"),
                       (t.avg != nil && y.avg != nil) ? deltaD(t.avg! - y.avg!) + Text(" 比昨天") : noY)) {
            DayBars(values: mon.dailyAvgs(days: bars, device: device))
        })
        let d = AnyView(KpiCard(label: "今天问题", value: "\(t.problems)", unit: "次", bars: bars,
                foot: (t.problems == 0 ? "没有问题" : t.problemsFixed ? "均已自动修复" : "仍有未修复项",
                       delta(t.problems - y.problems, unit: "", good: false) + Text(" 比昨天"))) {
            HourBars(values: t.problemCounts, now: t.hourNow, n: bars, color: C.danger, nowTintsBar: false)
        })
        return [a, b, c, d]
    }

    /// 带正负号的变化；good = true 涨是好事（绿）、false 涨是坏事（红）、nil 不上色
    private static func delta(_ d: Int, unit: String, good: Bool?) -> Text {
        let s = d > 0 ? "+\(d)\(unit)" : d < 0 ? "−\(-d)\(unit)" : "0\(unit)"
        guard let good, d != 0 else { return Text(s).foregroundColor(C.fg) }
        return Text(s).foregroundColor((d > 0) == good ? C.ok : C.danger)
    }
    private static func deltaD(_ d: Double) -> Text {
        let s = abs(d) < 0.05 ? "0 秒" : (d > 0 ? "+" : "−") + String(format: "%.1f 秒", abs(d))
        return Text(s).foregroundColor(abs(d) < 0.05 ? C.fg : d < 0 ? C.ok : C.danger)   // 变快是好事
    }
}

/// 总览的一排卡：按整页 4 列栅格摆，每张占 spans[i] 列。宽度只看外面给多少，不看卡片内容，
/// 所以窗口怎么缩都不会被卡片撑出去，竖缝也总落在 4 列的缝上
/// 总览第一行：面包屑 + 右边一行英文状态（装饰：10 号等宽、最浅的灰）。固定在工具栏那一行，不跟着滚
struct OverviewTopBar: View {
    private var store: PanelStore { PanelStore.shared }
    private var app: AppModel { AppModel.shared }

    /// 放进工具栏那一行的样子（和页面同宽同边距）
    @MainActor static var pinned: some View {
        OverviewTopBar()
            .padding(.top, (Space.toolbarRow - 30) / 2).padding(.horizontal, Space.page)
            .frame(maxWidth: 1240).frame(maxWidth: .infinity)
            .allowsHitTesting(false)   // 只有字；点击照旧归顶部那一行（拖动、双击）
            .enterIn(0)
    }

    var body: some View {
        // 右边原来的英文状态（SYS.OK · 2 DEVICES · SRV …）12-05 去掉：问候那行和设备卡已经说了同样的事
        HStack(alignment: .firstTextBaseline) {
            (Text("Jarvis  ›  ").foregroundColor(C.fg2) + Text("总览").foregroundColor(C.fg)).font(.system(size: 12))
            Spacer()
        }
        .frame(height: 30)
    }
}

private struct SpanRow: Layout {
    let spans: [Int]
    var cols = 4
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 800,
               height: proposal.height ?? subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let col = (b.width - CGFloat(cols - 1) * Lay.gap) / CGFloat(cols)
        var x = b.minX
        for (i, v) in subviews.enumerated() {
            let n = CGFloat(i < spans.count ? spans[i] : 1), w = (n * col + (n - 1) * Lay.gap).rounded()
            v.place(at: CGPoint(x: x, y: b.minY), proposal: ProposedViewSize(width: w, height: b.height))
            x += w + Lay.gap
        }
    }
}

/// 数字卡：名字在托盘标题栏；白卡里左边 Space Mono 大数字、右边小图（和数字同高、顶底对齐）；底栏一句补充 + 比昨天
private struct KpiCard<Chart: View>: View {
    let label: String
    let value: String
    var unit: String? = nil
    let bars: Int
    let foot: (String, Text)
    var toggle: (Bool, (Bool) -> Void)? = nil   // 标题栏右边的开关（对话设置的自动修复卡）
    @ViewBuilder var chart: Chart
    var body: some View {
        Tray(title: label, foot: foot, trailing: {
            if let toggle { BlackSwitch(isOn: toggle.0, label: label, onChange: toggle.1) }
        }) {
            // 白卡里数字字顶、数字基线离白卡上下边各 kpiPadV，数字左边、小图右边离左右边各 Lay.inPad。
            // 数字区定宽（kpiNumW），所以四张小图同宽、同起点
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {   // Space Mono 数字右边自带留白，4 就够
                    NumFont.number(value, size: Lay.kpiNum, kerning: -2).foregroundStyle(C.fg).lineLimit(1)
                        .contentTransition(.numericText())
                        .animation(Motion.swap, value: value)
                    if let unit { Text(unit).font(.system(size: 13)).foregroundStyle(C.fg2) }
                }
                .fixedSize().padding(.leading, -Lay.numInkX)
                .frame(width: Lay.kpiNumW, alignment: .leading)
                chart.frame(width: Lay.kpiChartW(bars), height: Lay.kpiCap)   // 没有文字的视图，基线 = 底边
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .frame(height: Lay.kpiCap + Lay.numDescent, alignment: .bottom)
            .padding(.horizontal, Lay.inPad).padding(.top, Lay.kpiPadV)
            .padding(.bottom, Lay.kpiPadV - Lay.numDescent)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// 卡内第一行的图例：小方块（方块图）或小圆点（折线图）+ 文字
private func legendItem(_ c: Color, _ s: String, dot: Bool = false) -> some View {
    HStack(spacing: 6) {
        Group { if dot { Circle().fill(c).frame(width: 8, height: 8) } else { RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(c).frame(width: 10, height: 10) } }
        Text(s)
    }
    .font(.system(size: 12)).foregroundStyle(C.fg2).fixedSize()
}

/// 叫醒趋势：今天 / 7 天 / 30 天
private struct TrendCard: View {
    private var span: Monitor.Span { PanelStore.shared.trendSpan }
    var body: some View {
        let bins = Monitor.shared.trend(span)
        let total = bins.reduce(0) { $0 + $1.ok + $1.fail }
        Tray(title: "叫醒趋势",
             foot: ("一格 = \(CellStack.unit(bins)) 次", Text("共 ") + Text("\(total)").foregroundColor(C.fg) + Text(" 次"))) {
            VStack(spacing: Space.m) {
                HStack(alignment: .center, spacing: Space.m) {
                    legendItem(C.chart, "接通"); legendItem(C.chartMid, "未接通"); legendItem(C.now, span == .day ? "现在" : "今天")
                    Spacer(minLength: 0)
                    Segmented(items: [("day", "今天"), ("week", "7 天"), ("month", "30 天")], selection: span.rawValue) {
                        let v = Monitor.Span(rawValue: $0) ?? .day
                        PanelStore.shared.trendHover = nil
                        withAnimation(Motion.swap) { PanelStore.shared.trendSpan = v }
                    }
                }
                .frame(height: Lay.rowH)
                CellStack(bins: bins, labels: labels(bins.count), axis: axis(bins.count), now: bins.count - 1 - (span == .day ? 23 - Calendar.current.component(.hour, from: Date()) : 0))
                    .id(span)
                    .transition(.opacity)
            }
            .padding(Lay.inPad)
        }
    }
    private func day(_ back: Int) -> Date { Calendar.current.date(byAdding: .day, value: -back, to: Date())! }
    private func labels(_ n: Int) -> [String] {
        if span == .day { return (0..<24).map { String(format: "%02d:00 – %02d:00", $0, ($0 + 1) % 24) } }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M 月 d 日 EEE"
        return (0..<n).map { f.string(from: day(n - 1 - $0)) }
    }
    private func axis(_ n: Int) -> [(Int, String)] {
        if span == .day { return stride(from: 0, to: 24, by: 3).map { ($0, String(format: "%02d", $0)) } }
        let f = DateFormatter(); f.dateFormat = "M/d"
        let step = span == .week ? 1 : 5
        return stride(from: (n - 1) % step, to: n, by: step).map { ($0, $0 == n - 1 ? "今天" : f.string(from: day(n - 1 - $0))) }
    }
}

/// 接通速度：最近 20 次的折线。和趋势卡同一个结构：第一行图例，下面绘图框，底栏一句结论
private struct RespCard: View {
    let today: Monitor.Today
    let yesterday: Monitor.Today
    var body: some View {
        let waits = Monitor.shared.recentWaits(20)
        Tray(title: "接通速度", foot: ("近 \(waits.count) 次（秒）", Text(insight(waits)))) {
            VStack(spacing: Space.m) {
                HStack(alignment: .center, spacing: Space.m) {
                    legendItem(C.now, "最后一次", dot: true); legendItem(C.danger, "超过 3 秒", dot: true)
                    Spacer(minLength: 0)
                }
                .frame(height: Lay.rowH)
                LatencyLine(values: waits)
            }
            .padding(Lay.inPad)
        }
    }
    private func insight(_ ws: [Double]) -> String {
        guard let a = today.avg else { return today.connected > 0 ? "今天无用时记录" : "今天无接通" }
        guard let b = yesterday.avg else { return ws.allSatisfy { $0 <= 3 } ? "都在 3 秒内" : "有超过 3 秒的" }
        let d = a - b
        return abs(d) < 0.05 ? "和昨天一样快" : String(format: d < 0 ? "比昨天快 %.1f 秒" : "比昨天慢 %.1f 秒", abs(d))
    }
}

/// 列表卡的表头（设备卡、事件卡共用同一个高度和字）
private func listHeader<V: View>(@ViewBuilder _ content: () -> V) -> some View {
    HStack(spacing: Space.m) { content() }
        .font(.system(size: 11)).foregroundStyle(C.fg2)
        .frame(height: Lay.listHead)
}
private var listLine: some View { Rectangle().fill(C.line).frame(height: 1) }

/// 设备：服务器 + 接线 + 每台设备，一行一个状态胶囊。和最近事件卡同表头、同行高
private struct DevicesCard: View {
    let rows: Int   // 卡按几行的高度画（并排时和事件卡一样）
    private var store: PanelStore { PanelStore.shared }
    private var app: AppModel { AppModel.shared }
    static var rowCount: Int { min(6, (AppModel.shared.grokMode ? 2 : 1) + max(1, PanelStore.shared.devices.count)) }

    var body: some View {
        let data = rowsData()
        let on = store.devices.filter(\.reachable).count
        Tray(title: "设备", foot: ("", Text("\(on)").foregroundColor(C.fg) + Text(" 台在线"))) {
            VStack(spacing: 0) {
                listHeader { Text("名称"); Spacer(minLength: 0); Text("状态") }
                ForEach(Array(data.enumerated()), id: \.offset) { _, r in
                    listLine
                    HStack(spacing: Space.s) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.0).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1)
                            Text(r.1).font(.system(size: 11)).monospacedDigit().foregroundStyle(C.fg2).lineLimit(1)
                        }
                        Spacer(minLength: Space.s)
                        Pill(text: r.2, kind: r.3)
                    }
                    .frame(height: Lay.listRow)
                }
                if store.devices.isEmpty {   // 12-06：原来服务器没开时只剩两行、下面一大块白
                    listLine
                    EmptyNote(text: store.serverOk == false ? "无法读取设备" : store.serverOk == nil ? "正在连接…" : "无设备", bare: true)
                        .frame(maxHeight: .infinity)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, Lay.inPad)
        }
    }
    private func rowsData() -> [(String, String, String, Pill.Kind)] {
        var out: [(String, String, String, Pill.Kind)] = []
        let srv: (String, Pill.Kind) = switch store.serverOk { case .some(false): ("未运行", .bad); case .none: ("正在连接…", .plain); default: ("正常", .ok) }
        out.append(("服务器", "\(store.snap.serverTime)", srv.0, srv.1))
        let line: (String, String, Pill.Kind) = {
            if let p = app.problems.first { return (p.title, "异常", .bad) }
            if store.serverOk == false { return ("Grok Bot", "未运行", .plain) }   // 服务器没开时别显示「正在启动…」
            switch app.bridgeState {
            case .inCall(let bot): return ("Grok Bot · \(bot)", "通话中", .ok)
            case .starting: return ("Grok Bot", "正在启动…", .plain)
            case .problem(let m): return (m, "异常", .bad)
            default: return ("Grok Bot", "待机", .plain)
            }
        }()
        if app.grokMode { out.append(("接线", line.0, line.1, line.2)) }   // Seed 不经过接线桥（12-06：原来一直显示「Grok Bot 正在启动…」）
        for d in store.devices {
            let when = d.reachable ? store.devStatus(d) : (d.lastContact > 0 ? Fmt.ago(store.snap.now - d.lastContact) : "从未连接")
            out.append((d.name, when, d.reachable ? "在线" : "离线", d.reachable ? .ok : .plain))
        }
        return Array(out.prefix(6))
    }
}

/// 最近事件：表格（时间 / 来源 / 事件 / 结果 … 用时）。前四列靠左成组，用时靠右
struct RecentEventsCard: View {
    let rows: Int
    var body: some View {
        let mon = Monitor.shared
        let evs = Array(mon.events.prefix(rows))
        let day0 = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        let todayN = mon.events.reduce(0) { $0 + ($1.ts >= day0 ? 1 : 0) }
        Tray(title: "最近事件", foot: ("", Text("今天 ") + Text("\(todayN)").foregroundColor(C.fg) + Text(" 条"))) {
            Button { go(.events) } label: {
                Text("全部 ›").font(.system(size: 12)).foregroundStyle(PanelStore.shared.hover == "all-events" ? C.fg : C.fg2)
                    .padding(.horizontal, 6).frame(height: 22).contentShape(Rectangle())
            }
            .buttonStyle(RowPress(radius: Radius.item)).padding(.trailing, -6)
            .hoverKey("all-events")
        } content: {
            VStack(spacing: 0) {
                listHeader { columns(Text("时间"), Text("来源"), Text("事件"), Text("结果"), Text("用时")) }
                if evs.isEmpty {
                    listLine
                    EmptyNote(text: "无事件", bare: true).frame(maxHeight: .infinity)
                } else {
                    ForEach(evs, id: \.id) { e in
                        listLine
                        cells(e).frame(height: Lay.listRow)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, Lay.inPad)
        }
    }

    /// 五列的宽度只写在这一处，表头和每一行共用
    @ViewBuilder private func columns<A: View, B: View, C3: View, D: View, E: View>(_ a: A, _ b: B, _ c: C3, _ d: D, _ e: E) -> some View {
        a.frame(width: 40, alignment: .leading)
        b.frame(width: 76, alignment: .leading)
        c.frame(minWidth: 48, maxWidth: .infinity, alignment: .leading).layoutPriority(1)   // 空白全给事件名（12-05：原来封顶 140，名字被截成「StopWa…」，右边却空着）
        d.frame(width: 84, alignment: .leading)
        e.frame(width: 60, alignment: .trailing)
    }

    private func cells(_ e: Ev) -> some View {
        let f = EventList.hm
        let (ev, pill, kind) = Self.describe(e)
        return HStack(alignment: .center, spacing: Space.m) {
            columns(
                Text(f.string(from: Date(timeIntervalSince1970: e.ts))).font(.system(size: 12)).monospacedDigit().foregroundStyle(C.fg2),
                Text(e.displayName).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1),
                Text(ev).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1)
                    .help([e.displayText, e.displayDetail].compactMap { $0 }.joined(separator: " · ")),
                Group { if let pill { Pill(text: pill, kind: kind) } else { Text("") } },
                Text(e.value.map { EventList.dur($0, call: e.text == "通话结束") } ?? "—").font(.system(size: 12)).monospacedDigit()
                    .foregroundStyle(C.fg2).lineLimit(1))
        }
    }

    /// 事件 → （事件名，结果胶囊文字，胶囊颜色）。没接通是灰，红只留给要处理的问题
    static func describe(_ e: Ev) -> (String, String?, Pill.Kind) {
        switch e.text {
        case "叫醒，接通 Grok Bot": return ("叫醒", "已接通", .ok)
        case "叫醒": return e.value != nil ? ("叫醒", "已接通", .ok) : ("叫醒", "已叫醒", .plain)
        case "叫醒后没接通": return ("叫醒", "未接通", .plain)
        case "通话结束": return ("通话结束", "已挂断", .plain)
        case "占线": return ("叫醒", "占线", .plain)
        default:
            // 只有真的自动修了（重新打开 / 重启）才叫「已自动修好」；自己好了的是「已恢复」，和事件页一样
            if let fx = e.displayFixed {
                if fx == "已重新打开" || fx == "已重启" { return (e.displayText, "已自动修复", .warn) }
                return (e.displayText, fx, fx.hasPrefix("已") ? .ok : .plain)
            }
            return (e.displayText, e.bad ? "需要处理" : nil, e.bad ? .bad : .plain)
        }
    }
}

// MARK: 日志

struct LogsPage: View {
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 12-05 和事件页、对话记录页一样：控件放标题行右边；日志框用多层卡，路径和行数进底栏
            HStack(alignment: .bottom, spacing: Space.s) {
                PageHead(title: "日志", sub: "")
                Segmented(items: [("all", "全部"), ("warning", "警告和错误"), ("error", "错误")],
                          selection: store.logLevel) { store.setLogLevel($0) }
                HStack(spacing: Space.s) {   // 包成 28 高、居中：开关自己只有 16 高，按底对齐会比旁边的控件低一截
                    Text("自动刷新").font(.system(size: 13)).foregroundStyle(C.fg)
                    BlackSwitch(isOn: store.logAuto, label: "自动刷新") { store.setLogAuto($0) }
                }
                .frame(height: Ctl.h).padding(.leading, Space.s)
                OpStatus(key: "logs")
                PillButton(title: "刷新", disabled: Ops.shared.busy("logs")) { store.refreshLogs() }
            }
            Tray(foot: (ServerHost.logPath, Text(store.logLines.isEmpty ? "" : "\(store.logLines.count) 行"))) { LogBox() }
                .padding(.top, Space.xl + Space.s)   // 标题 → 内容 32（全站一样）
        }
        .onAppear { store.pageChanged() }
    }
}

private struct LogBox: View {
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if store.logError || !store.logLoaded || store.logLines.isEmpty {
                        EmptyView()   // 空状态画在框正中（下面 overlay），不贴在第一行（12-06）
                    } else {
                        ForEach(Array(store.logLines.enumerated()), id: \.offset) { i, l in
                            line(l, kind: l.contains("-ERROR-") || l.contains("-CRITICAL-") ? 2 : l.contains("-WARNING-") ? 1 : 0).id(i)
                        }
                    }
                }
                .padding(.vertical, Space.l)
                .textSelection(.enabled)
            }
            .defaultScrollAnchor(.bottom)
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 40
            } action: { _, atBottom in store.logAtBottom = atBottom }
            .onChange(of: store.logVersion) { _, _ in
                // 往上翻着看旧日志时不跳回底部（原来每 3 秒刷新一次就跳一次）
                if store.logFollow, let last = store.logLines.indices.last { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay {
            let empty: String? = store.logError ? "无法读取日志。请确认服务器正在运行，然后刷新。"
                : !store.logLoaded ? "正在读取…" : store.logLines.isEmpty ? (store.logLevel == "all" ? "无日志" : "无匹配日志") : nil
            if let empty { EmptyNote(text: empty, bare: true, danger: store.logError) }
        }
        .clipShape(RoundedRectangle(cornerRadius: Lay.cardR, style: .continuous))   // 白底和细边由外面的 Tray 画
    }

    private func line(_ s: String, kind: Int) -> some View {
        Text(s)
            .font(.system(size: 12, design: .monospaced))
            .lineSpacing(4)
            .foregroundStyle(kind == 2 ? C.danger : kind == 1 ? C.warn : C.fg2)
            .padding(.horizontal, Lay.inPad).padding(.vertical, 1)   // 在 Tray 白卡里：托盘 4 + 18 = 离外框 22，和其他卡的字同一条线
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(kind == 2 ? C.dangerSoft : kind == 1 ? C.warnSoft : .clear)
    }
}

// MARK: 设置

// 12-03 改版：和总览、设备页同一套多层卡、4 列栅格。
// 模型 = 两张并排的大卡，点卡切换（原来是一行下拉）；自动修复 = 两张数字卡（最近 24 天修好几次）+ 右上角开关
struct SettingsPage: View {
    private var store: PanelStore { PanelStore.shared }
    private var mon: Monitor { Monitor.shared }

    var body: some View {
        let w = store.overviewWidth
        let wide = w >= 860
        let bars = Lay.kpiBars(cardWidth: wide ? (w - Lay.gap) / 2 : w)
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { store.overviewWidth = $0 }
            PageHead(title: "对话设置", sub: "")
            if store.serverOk == false {
                EmptyNote(text: "服务器未运行。更改无法保存。", minH: Lay.listRow).padding(.top, Space.xl + Space.s)
            }
            // 12-03 晚改版（系统设置式单列）：分段控件选「看哪个模型」，简介里「改用」才是真的切换；
            // 下面只放这个模型的设置（Seed = 助手的名字、人设…；Grok Bot = 设备上的 bot 名单），保存 / 还原固定在最底下
            secRow("实时语音模型", "下次通话生效") { OpStatus(key: "provider") }
            let cards = Fmt.providers.map { p in ModelCard(key: p.0) }
            if wide {
                SpanRow(spans: [2, 2]) { cards[0]; cards[1] }.frame(height: ModelCard.height)
            } else {
                VStack(spacing: Lay.gap) { ForEach(Array(cards.enumerated()), id: \.offset) { _, c in c.frame(height: ModelCard.height) } }
            }
            // 12-03 晚（用户）：下面是这个模型的设置，做成系统设置那样的列表，点一行弹窗改（类似 Codex），不再铺卡片
            if store.snap.provider == "seed" {
                let m = store.snap.mem
                secRow(m.botName, "下次通话生效") {
                    if m.loaded {
                        Text(verbatim: "已用 \(m.used) / \(m.limit) 字").font(.system(size: 12)).monospacedDigit()
                            .foregroundStyle(m.used > m.limit ? C.danger : C.fg2)
                    }
                }
                SeedList()
            } else {
                secRow("Grok Bot", "保存后设备随即更新") { EmptyView() }
                BotsList()
            }
            if let audio = store.snap.recordAudio {
                secRow("使用与隐私", "") { EmptyView() }
                GroupCard {
                    SettingRow(title: "允许语音操作电脑", desc: "控制 Mac 和发起 Codex 任务。关闭后，已开始的任务会继续执行。") {
                        OpStatus(key: "toggle_codex")
                        BlackSwitch(isOn: store.snap.controlEnabled, label: "允许语音操作电脑") {
                            store.toggleOption("toggle_codex", on: $0)
                        }.disabled(Ops.shared.busy("toggle_codex") || store.serverOk != true)
                    }
                    if store.snap.provider == "seed", let voiceprint = store.snap.voiceprint {
                        VoiceprintRow(voiceprint: voiceprint)
                    }
                    SettingRow(title: "保存调试录音", desc: "将唤醒片段和 Grok 通话保存到本机。从下一通生效，关闭后保留已有文件。") {
                        OpStatus(key: "toggle_audio")
                        BlackSwitch(isOn: audio, label: "保存调试录音") {
                            store.toggleOption("toggle_audio", on: $0)
                        }.disabled(Ops.shared.busy("toggle_audio") || store.serverOk != true)
                    }
                }
            }
            secRow("自动修复", "") { EmptyView() }
            let g = mon.fixDaily(src: "grok", days: bars), s = mon.fixDaily(src: "server", days: bars)
            let a = KpiCard(label: "Grok Bot 退出时自动重新打开", value: "\(g.reduce(0, +))", unit: "次", bars: bars,
                            foot: ("后台静默打开", Text(lastFix("grok"))),
                            toggle: (mon.autoGrok, { mon.autoGrok = $0 })) {
                HourBars(values: g, now: g.count - 1, n: bars)
            }
            let b = KpiCard(label: "服务器无响应时自动重启", value: "\(s.reduce(0, +))", unit: "次", bars: bars,
                            foot: ("", Text(lastFix("server"))),
                            toggle: (mon.autoServer, { mon.autoServer = $0 })) {
                HourBars(values: s, now: s.count - 1, n: bars)
            }
            // Seed 不用 Grok Bot：只留服务器那张（12-06）
            let grok = store.snap.provider == "grokcall"
            if wide {
                if grok { SpanRow(spans: [2, 2]) { a; b }.frame(height: Lay.kpiH) }
                else { SpanRow(spans: [2, 2]) { b; Color.clear }.frame(height: Lay.kpiH) }
            } else {
                VStack(spacing: Lay.gap) { if grok { a.frame(height: Lay.kpiH) }; b.frame(height: Lay.kpiH) }
            }
        }
    }

    /// 小节标题一行：名字 13 中等 + 说明 12 灰，右边放状态
    private func secRow<T: View>(_ title: String, _ sub: String, @ViewBuilder trailing: () -> T) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(C.fg)
            Text(sub).font(.system(size: 12)).foregroundStyle(C.fg2).lineLimit(1)
            Spacer(minLength: Space.m)
            trailing()
        }
        .padding(.top, Space.xl + Space.s).padding(.bottom, Space.m)   // 和 SecHead 一样：上 32、下 12
    }

    private func lastFix(_ src: String) -> String {
        guard let t = mon.lastFix(src: src) else { return "无记录" }
        return "上次 " + Fmt.ago(Date().timeIntervalSince1970 - t)
    }
}

/// 大卡里的小卡（12-03 晚）：白底、细边、圆角 8；标题栏和底栏都在白卡里面（外面那张大卡才是灰托盘），比托盘轻一档
private struct SubCard<Content: View, Trailing: View>: View {
    var title: String? = nil
    var foot: (String, Text)? = nil
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            if let title {
                HStack(alignment: .center, spacing: 8) {
                    Text(title).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1)   // 和 Tray 标题同一档（13 常规）
                    Spacer(minLength: 8)
                    trailing
                }
                .padding(.horizontal, Lay.inPad).frame(height: 36)
                listLine
            }
            content.frame(maxWidth: .infinity, alignment: .topLeading)
            if let foot {
                HStack(alignment: .firstTextBaseline) {
                    Text(foot.0).lineLimit(1)
                    Spacer(minLength: 8)
                    foot.1.lineLimit(1)
                }
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(C.fg2)
                .padding(.horizontal, Lay.inPad).frame(height: 28)
            }
        }
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(C.card))
        .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(C.cardEdge, lineWidth: 1))
    }
}

extension SubCard where Trailing == EmptyView {
    init(title: String? = nil, foot: (String, Text)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title; self.foot = foot; self.trailing = EmptyView(); self.content = content()
    }
}

/// 一个模型一张大卡（12-03 改：站在用户角度说清楚）：名字 22 → 三行「谁在接话 / 谁在办事 / 设备上有几个」→ 各自能做什么（两边不一一对比，各写各的长处）。
/// 点卡切换；正在用的那张描深色边，底栏写「当前模型」。
private struct ModelCard: View {
    let key: String
    private var store: PanelStore { PanelStore.shared }
    static let rows = 3
    static let caps = 5           // 两边都写 5 条，卡片一样高
    static let capRow: CGFloat = 28
    static let headRow: CGFloat = 60   // 头像 + 名字那一行
    static var height: CGFloat {
        Lay.trayPad * 2 + Lay.headH + Lay.footH + Self.headRow + CGFloat(rows) * (Lay.listRow + 1)
            + 1 + Space.l * 2 + CGFloat(caps) * capRow
    }

    var body: some View {
        let on = store.snap.provider == key
        let busy = Ops.shared.busy("provider")
        let hover = store.hover == "model-\(key)"
        let m = Self.info[key] ?? Self.info["grokcall"]!
        Button {
            guard !on && !busy else { return }
            if key == "grokcall" { Onboarding.prepareGrok() }
            else { store.setProvider(key) }
        } label: {
            Tray(title: on ? "使用中" : "实时语音",
                 foot: (m.note, on ? (Text(Image(systemName: "checkmark")) + Text(" 当前模型")).foregroundColor(C.fg) : Text(busy ? "" : key == "grokcall" ? "设置并切换" : "改用"))) {
                VStack(alignment: .leading, spacing: 0) {
                    // 头像 = 设备主页上会看到的那个球：Seed 是蓝球（服务器 botList.SEED_COLOR），Grok Bot 是主 bot 的黑球
                    HStack(spacing: Space.s) {
                        BotAvatar(color: key == "seed" ? BotAvatar.seed : nil, size: 28)
                        // 17 中等（Title 2）：卡里的名字比页面标题 22 低一档
                        Text(m.name).font(.system(size: 17, weight: .medium)).foregroundStyle(C.fg).lineLimit(1)
                    }
                    .frame(height: Self.headRow, alignment: .center)
                    ForEach(Array(m.rows.enumerated()), id: \.offset) { _, r in
                        listLine
                        TrayKV(key: r.0, value: r.1 == "1 个助手" ? "1 个助手“\(store.snap.mem.botName)”" : r.1)
                    }
                    listLine
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(m.caps, id: \.self) { c in
                            HStack(spacing: Space.s) {
                                Image(systemName: "checkmark").font(.system(size: 11, weight: .medium)).foregroundStyle(C.fg2)
                                Text(c).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1)
                            }
                            .frame(height: Self.capRow)
                        }
                    }
                    .padding(.vertical, Space.l)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Lay.inPad)
            }
            // 12-03 晚（用户）：没选中的那张置灰（只靠描边分不清），鼠标放上去亮一点，点它就改用
            .saturation(on ? 1 : 0)
            .opacity(on ? 1 : hover && !busy ? 0.8 : 0.5)
            .overlay(RoundedRectangle(cornerRadius: Lay.trayR, style: .continuous)
                .strokeBorder(on ? C.fg : .clear, lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: Lay.trayR, style: .continuous))
        }
        .buttonStyle(.plain)   // 不用 .disabled：会把正在用的那张画淡（点它本来就什么都不做）
        .hoverKey("model-\(key)")
        .animation(Motion.hover, value: hover)
        .animation(Motion.out(0.2), value: on)
        .accessibilityLabel("\(m.name)\(on ? "，正在使用" : "")")
    }

    struct Info { let name: String; let rows: [(String, String)]; let caps: [String]; let note: String }
    // 事实来源：服务器 seedRealtime.py（豆包实时语音接话，查资料 / 办事交给本机 Codex，manage_timer 定时）、
    // memoryStore.py（长期记忆）；Grok Bot （xAI 实时语音接话，send_task 交给 bot 后台办，transfer_the_call 转接）
    static let info: [String: Info] = [
        "grokcall": Info(name: "Grok Bot",
                         rows: [("接话", "Grok 实时语音（xAI）"), ("办事", "Grok Bot 里的 bot"), ("设备上", "多个 bot，可切换")],
                         caps: ["联网搜索", "每个 bot 有自己的人设和记忆", "使用看板、已连接的 App 和云电脑",
                                "通话中转给其他 bot", "挂断后在 Grok Bot 里生成文字摘要"],
                         note: "需要打开 Grok Bot"),
        "seed": Info(name: "Seed-Realtime 1.0",
                     rows: [("接话", "豆包实时语音（字节跳动）"), ("办事", "这台 Mac 上的 Codex"), ("设备上", "1 个助手")],
                     caps: ["联网查资料、新闻和天气", "查看日程、邮件、提醒事项和文件", "操作这台 Mac",
                            "设置定时提醒和倒计时", "记住你的称呼和交代过的事"],
                     note: "无需打开 Grok Bot · 0.2 元/分钟"),
    ]
}

/// 对话设置里的一行：名字 + 右边当前值 + ›，点了弹窗（系统设置 / Codex 那种）
private struct ConvRow: View {
    let title: String
    var desc: String? = nil
    let value: String
    let dialog: String
    private var store: PanelStore { PanelStore.shared }
    var body: some View {
        let hot = store.hover == "conv-\(dialog)"
        Button { store.openDialog(dialog) } label: {
            SettingRow(title: title, desc: desc) {
                HStack(spacing: Space.s) {
                    Text(value).font(.system(size: 13)).foregroundStyle(C.fg2).lineLimit(1).truncationMode(.tail)
                    Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(C.fg3)
                }
                .frame(maxWidth: 560, alignment: .trailing)
            }
            .background(RoundedRectangle(cornerRadius: Radius.item, style: .continuous).fill(hot ? C.hover : .clear).padding(2))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .hoverKey("conv-\(dialog)")
        .animation(Motion.hover, value: hot)
        .accessibilityLabel("\(title)，\(value)")
    }
}

/// 用 Seed 时：名称、称呼、人设、说话风格、记住的事项
private struct SeedList: View {
    private var store: PanelStore { PanelStore.shared }
    var body: some View {
        let m = store.snap.mem
        if !m.loaded {
            GroupCard { SettingRow(title: store.serverOk == false ? "无法读取。请确认服务器正在运行。" : "正在读取…") { EmptyView() } }
        } else {
            GroupCard {
                ConvRow(title: "名称", desc: "也显示在设备上", value: m.botName, dialog: "name")
                ConvRow(title: "对你的称呼", value: m.userName.isEmpty ? "未设置" : m.userName, dialog: "user")
                ConvRow(title: "声音", desc: "通话和唤醒回应都用这个声音", value: store.voiceName(store.snap.speaker), dialog: "voice")
                ConvRow(title: "人设", value: (m.persona.isEmpty ? "默认" : "已自定义") + " · \(m.effPersona.count) 字", dialog: "persona")
                ConvRow(title: "说话风格", value: (m.style.isEmpty ? "默认" : "已自定义") + " · \(m.effStyle.count) 字", dialog: "style")
                ConvRow(title: "记住的事项", desc: "通话中说“记住……”即可添加", value: m.notes.isEmpty ? "无" : "\(m.notes.count) 条", dialog: "notes")
            }
        }
    }
}

/// 用 Grok Bot 时：设备上显示哪些 bot
private struct BotsList: View {
    private var store: PanelStore { PanelStore.shared }
    var body: some View {
        let names = [store.botMain] + store.botSelected.map(\.name)
        let value = store.botsLoaded ? names.joined(separator: "、")
            : store.botsError != nil ? "无法读取" : "正在读取…"
        GroupCard {
            ConvRow(title: "显示在设备上", desc: "按顺序显示，最多 \(store.botMax + 1) 个", value: value, dialog: "bots")
        }
    }
}

/// 对话设置的弹窗（12-03 晚）：盖住整个窗口，居中一张浮层；取消 = 丢掉改动，保存成功才关。Esc = 取消
struct ConvDialog: View {
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        let k = store.dialog ?? ""
        ZStack {
            Color.black.opacity(0.18).ignoresSafeArea()
                .contentShape(Rectangle()).onTapGesture {}   // 点外面不关（和系统表单一样，免得误丢改动）
            VStack(alignment: .leading, spacing: Space.l) {
                Text(title(k)).font(.system(size: 17, weight: .medium)).foregroundStyle(C.fg)
                content(k)
                footer(k)
            }
            .padding(Space.xl)
            .frame(width: width(k))
            .floating()
        }
    }

    private func title(_ k: String) -> String {
        switch k {
        case "name": "名称"
        case "user": "对你的称呼"
        case "persona": "人设"
        case "style": "说话风格"
        case "notes": "记住的事项"
        case "voice": "声音"
        default: "设备上的 bot"
        }
    }
    private func width(_ k: String) -> CGFloat {
        switch k { case "name", "user": 440; case "voice": 520; default: 720 }   // bot 名单原来 960，默认窗口 1180 下被裁
    }

    @ViewBuilder private func content(_ k: String) -> some View {
        switch k {
        case "name":
            field(Binding(get: { store.pName }, set: { store.pName = String($0.prefix(PanelStore.nameMax)) }), prompt: "豆豆")
            note("此名称也会显示在设备上。")
        case "user":
            field(Binding(get: { store.pUser }, set: { store.pUser = String($0.prefix(PanelStore.nameMax)) }), prompt: "你")
            note("留空时称呼“你”。")
        case "persona":
            editor(Binding(get: { store.pPersona }, set: { store.pPersona = $0 }), max: PanelStore.personaMax,
                   isDefault: store.pPersona == store.snap.mem.defaultPersona)
        case "style":
            editor(Binding(get: { store.pStyle }, set: { store.pStyle = $0 }), max: PanelStore.styleMax,
                   isDefault: store.pStyle == store.snap.mem.defaultStyle)
        case "notes":
            notes
            note("通话中说“记住……”即可添加。")
        case "voice":
            voices
            if let e = store.previewError { Text(e).font(.system(size: 12)).foregroundStyle(C.danger) }
            else { note("下次通话生效。") }
        default:
            BotsSection()
        }
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(C.fg2)
    }

    private func field(_ text: Binding<String>, prompt: String) -> some View {
        TextField("", text: text, prompt: Text(prompt).foregroundStyle(C.fg3))
            .textFieldStyle(.plain).font(.system(size: 13)).foregroundStyle(C.fg)
            .padding(.horizontal, 10).frame(height: Ctl.h)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(C.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(C.fieldEdge, lineWidth: 1))
            .onSubmit { save(store.dialog ?? "") }
    }

    private func editor(_ text: Binding<String>, max: Int, isDefault: Bool) -> some View {
        let n = text.wrappedValue.count
        return VStack(alignment: .leading, spacing: Space.s) {
            TextEditor(text: text)
                .font(.system(size: 13)).foregroundStyle(C.fg)
                .scrollContentBackground(.hidden).lineSpacing(3)
                .padding(.horizontal, 6).padding(.vertical, Space.s)
                .frame(height: 320)
                .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(C.field))
                .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(C.fieldEdge, lineWidth: 1))
            HStack(spacing: Space.s) {
                Text(isDefault ? "默认" : "已自定义").font(.system(size: 12)).foregroundStyle(C.fg2)
                Text(verbatim: "\(n) / \(max) 字").font(.system(size: 12)).monospacedDigit().foregroundStyle(n > max ? C.danger : C.fg2)
                Spacer(minLength: Space.m)
            }
        }
    }

    /// 声音：每行 = 选中勾 + 名字 + 说明 + 「试听」；点整行选中
    private var voices: some View {
        VStack(spacing: 0) {
            ForEach(Array(store.snap.speakers.enumerated()), id: \.element.id) { i, v in
                if i > 0 { Rectangle().fill(C.line).frame(height: 1).padding(.horizontal, Lay.inPad) }
                let on = store.pVoice == v.id
                let playing = store.previewing == v.id
                HStack(spacing: Space.m) {
                    Button { store.pVoice = v.id } label: {
                        HStack(spacing: Space.m) {
                            Image(systemName: "checkmark").font(.system(size: 13, weight: .medium))
                                .foregroundStyle(C.fg).opacity(on ? 1 : 0)
                            Text(v.name).font(.system(size: 13)).foregroundStyle(C.fg)
                            Text(v.desc).font(.system(size: 12)).foregroundStyle(C.fg2)
                            Spacer(minLength: Space.m)
                        }
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(v.name)，\(v.desc)\(on ? "，已选" : "")")
                    PillButton(title: playing ? "停止" : "试听", height: Ctl.small, hPad: 10) { store.playPreview(v.id) }
                }
                .padding(.horizontal, Lay.inPad).frame(height: Lay.listRow)
            }
        }
        .modifier(FieldBox())
    }

    @ViewBuilder private var notes: some View {
        let ns = store.snap.mem.notes
        if ns.count > 7 {
            ScrollView { notesList(ns) }.frame(height: 360).modifier(FieldBox())
        } else {
            notesList(ns).fixedSize(horizontal: false, vertical: true).modifier(FieldBox())   // 按内容高（原来空的也撑成一大块）
        }
    }

    private func notesList(_ ns: [Snapshot.Mem.Note]) -> some View {
        VStack(spacing: 0) {
            if ns.isEmpty {
                EmptyNote(text: "无事项", bare: true, minH: Lay.listRow)
            } else {
                ForEach(Array(ns.enumerated()), id: \.element.id) { i, n in
                    if i > 0 { Rectangle().fill(C.line).frame(height: 1).padding(.horizontal, Lay.inPad) }
                    HStack(spacing: Space.m) {
                        Text(n.text).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(2)
                            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                        OpStatus(key: "note-\(n.id)")
                        PillButton(title: "删除", kind: .danger, height: Ctl.small, hPad: 10, disabled: Ops.shared.busy("note-\(n.id)")) {
                            store.deleteNote(n.id)
                        }
                    }
                    .padding(.horizontal, Lay.inPad).frame(minHeight: Lay.listRow)
                }
            }
        }
    }

    @ViewBuilder private func footer(_ k: String) -> some View {
        HStack(spacing: Space.s) {
            if k == "bots" {
                if let e = store.botSaveError { Text("无法保存：\(e)").font(.system(size: 12)).foregroundStyle(C.danger).lineLimit(1) }
                else if store.botSaving { Text("正在保存…").font(.system(size: 12)).foregroundStyle(C.fg2) }
            } else if k == "voice" {
                OpStatus(key: "voice")
            } else if k != "notes" {
                // 12-05：「恢复默认」从输入框下面挪到底栏最左，和取消 / 保存同一行、同高 28（原来两排按钮叠着）
                if k == "persona" {
                    PillButton(title: "恢复默认", disabled: store.pPersona == store.snap.mem.defaultPersona) { store.defaultPersona() }
                } else if k == "style" {
                    PillButton(title: "恢复默认", disabled: store.pStyle == store.snap.mem.defaultStyle) { store.defaultStyle() }
                }
                OpStatus(key: "persona")
            }
            Spacer(minLength: Space.m)
            if k == "notes" {
                PillButton(title: "完成", kind: .primary) { store.dialog = nil }.keyboardShortcut(.defaultAction)
            } else {
                PillButton(title: "取消") { cancel(k) }
                PillButton(title: "保存", kind: .primary, disabled: !canSave(k)) { save(k) }.keyboardShortcut("s")
            }
        }
    }

    private func canSave(_ k: String) -> Bool {
        if k == "bots" { return store.botsDirty && !store.botSaving }
        if k == "voice" { return store.voiceDirty && !Ops.shared.busy("voice") }
        return store.personaDirty && !store.personaInvalid && !Ops.shared.busy("persona")
    }
    private func save(_ k: String) {
        guard canSave(k) else { return }
        if k == "bots" { store.saveBots { store.dialog = nil } }
        else if k == "voice" { store.saveVoice { store.stopPreview(); store.dialog = nil } }
        else { store.savePersona { store.dialog = nil } }
    }
    private func cancel(_ k: String) { store.closeDialog(k) }
}

// MARK: Bot（设备上能切换到哪些 bot；名单存在服务器上，设备每分钟来取一次）

// 12-03 改版：两张开关列表 → 两张多层卡。上面「显示在设备上」= 一排大头像（和设备上翻到的顺序一样，空位也画出来），
// 拖动排序、右上角 × 移除；下面「其他 bot」= 小卡网格，点一下加到最后。仍是先调后存（「还原」「保存」）
/// 「设备上的 bot」小节右边：状态字、还原、保存（先在页面上调，点「保存」才写进服务器、设备才更新；两个按钮一直在，没改动时变灰）
private struct BotsBar: View {
    private var store: PanelStore { PanelStore.shared }
    var body: some View {
        HStack(spacing: Space.s) {
            // 状态字：没存上（红）> 正在保存 > 未保存 > 刚存上（✓ 已保存，2 秒后淡出）
            HStack(spacing: Space.xs) {
                if store.botSaveError == nil && !store.botSaving && !store.botsDirty && store.botJustSaved {
                    Image(systemName: "checkmark").font(.system(size: 11, weight: .medium))
                }
                Text(store.botSaveError.map { "无法保存：\($0)" }
                     ?? (store.botSaving ? "正在保存…" : store.botsDirty ? "未保存" : store.botJustSaved ? "已保存" : ""))
            }
                .font(.system(size: 12)).foregroundStyle(store.botSaveError != nil ? C.danger : C.fg2)
                .lineLimit(1).fixedSize()
                .padding(.trailing, Space.xs)
                .frame(height: 28)
                .animation(Motion.out(0.2), value: store.botJustSaved)
                .accessibilityElement(children: .combine)
            PillButton(title: "还原", disabled: !store.botsDirty || store.botSaving) { store.revertBots() }
            PillButton(title: "保存", kind: .primary, disabled: !store.botsDirty || store.botSaving) { store.saveBots() }
                .keyboardShortcut("s")
        }
        .frame(height: 28)
    }
}

struct BotsSection: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        let sel = store.botSelected
        let wide = store.overviewWidth >= 860
        VStack(alignment: .leading, spacing: 0) {
            if let why = store.botsError, !store.botsLoaded {
                EmptyNote(text: "无法读取：\(why)")
            } else if !store.botsLoaded {
                // 还没读回来：别先画「已选 0 个」和一张只有主 bot 的卡，像是真的什么都没选
                EmptyNote(text: "正在读取…")
            } else {
                let cols = 4   // 在 720 宽的弹窗里：主 bot + 7 个位置 = 两排
                SubCard(title: "显示在设备上",
                     foot: ("拖动或右键点按以排序", Text("已选 ") + Text("\(sel.count + 1)").foregroundColor(C.fg) + Text(" / \(store.botMax + 1)"))) {   // 含主 bot，和「最多 N 个」一致
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Space.s), count: cols), spacing: Space.s) {
                        BotTile(name: store.botMain, color: nil, note: "主 bot")
                        ForEach(Array(sel.enumerated()), id: \.element.key) { i, b in
                            BotTile(name: b.name, color: b.color, note: "第 \(i + 2) 个", key: b.key, index: i, count: sel.count)
                        }
                        ForEach(0..<max(0, store.botMax - sel.count), id: \.self) { _ in BotSlot() }
                    }
                    .padding(Space.m)
                }
                .fixedSize(horizontal: false, vertical: true)
                // 这一组有东西就照常画：读不到 Grok Bot 花名册时，刚从上面移除的 bot 也得在这里看得见、能再加回去
                // （12-01 审查：原来这时只画一句提示，关掉的那一行直接消失，只能点「还原」）
                SubCard(title: "其他 bot",
                     foot: store.botsFull ? ("已满，请先移除一个。", Text("")) : nil) {
                    VStack(spacing: 0) {
                        if !store.botOthers.isEmpty {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: Space.s)], spacing: Space.s) {
                                ForEach(store.botOthers) { b in BotPick(bot: b) }
                            }
                            .padding(Space.m)
                        }
                        if !store.botRosterOk {
                            note("无法读取 bot。请打开并登录 Grok Bot。")
                        } else if store.botOthers.isEmpty {
                            note("已全部添加")
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Space.s)
            }
        }
        // 加 / 移除时格子挪位置。系统开了「减少动态效果」就不做位移（DESIGN.md 动效）
        .animation(reduce ? nil : Motion.out(0.2), value: store.botSelected)
        .animation(reduce ? nil : Motion.out(0.2), value: store.botOthers)
    }

    private func note(_ s: String) -> some View {
        Text(s).font(.system(size: 12)).foregroundStyle(C.fg2).frame(maxWidth: .infinity, minHeight: 64)
    }
}

/// bot 头像：它在 Grok Bot 里的头像颜色 + 两只白眼（和设备选 bot 界面里的圆球一样）；主 bot 是黑球白眼
struct BotAvatar: View {
    static let seed: UInt32 = 0x1084FE   // 和服务器 botList.SEED_COLOR 一样
    let color: UInt32?
    var size: CGFloat = 24
    var body: some View {
        ZStack {
            // 黑色的球（主 bot、黑色头像的 bot）在深色外观的卡片上看不出边，加一圈细边（和 DevAvatar 一样）
            let dark = color.map { ($0 >> 16 & 0xFF) + ($0 >> 8 & 0xFF) + ($0 & 0xFF) < 120 } ?? true
            Circle().fill(color.map { C.hex($0) } ?? Color.black)
                .overlay(Circle().strokeBorder(C.fieldEdge, lineWidth: dark ? 1 : 0))   // 12-05：cardEdge 在深色卡上和卡底几乎一样，换成控件边（深一档）
            FaceEyes(state: "idle", ball: color ?? 0).frame(width: size, height: size)   // 12-03：设备上真实的待机眼睛
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 「显示在设备上」的一格：大头像 + 名字 + 第几个。key 有值 = 能拖、能移除（主 bot 固定第一格）
private struct BotTile: View {
    let name: String
    let color: UInt32?
    let note: String
    var key: String? = nil
    var index = 0
    var count = 0
    private var store: PanelStore { PanelStore.shared }
    static let h: CGFloat = 128

    var body: some View {
        let targeted = key != nil && store.botDropTarget == key
        let hover = key != nil && store.hover == "tile-\(key!)"
        let face = VStack(spacing: Space.s) {
            BotAvatar(color: color, size: 52)
            VStack(spacing: 2) {
                Text(name).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1)
                Text(note).font(.system(size: 11)).foregroundStyle(C.fg2)
            }
        }
        .padding(.horizontal, Space.xs)
        .frame(maxWidth: .infinity).frame(height: Self.h)
        .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(targeted || hover ? C.hover : C.fill.opacity(0.5)))
        .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        Group {
            if let key {
                face
                    .draggable(key) {
                        HStack(spacing: Space.s) { BotAvatar(color: color); Text(name).font(.system(size: 13)).foregroundStyle(C.fg) }
                            .padding(.horizontal, 10).frame(height: 32)
                            .background(Capsule().fill(C.card)).overlay(Capsule().strokeBorder(C.cardEdge, lineWidth: 1))
                    }
                    .overlay(alignment: .topTrailing) {
                        Button { store.setBot(key, on: false) } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .medium)).foregroundStyle(C.fg2)
                                .frame(width: 20, height: 20).background(Circle().fill(C.card))
                                .overlay(Circle().strokeBorder(C.cardEdge, lineWidth: 1))
                                .contentShape(Circle())
                        }
                        .buttonStyle(PressScale())
                        .padding(6)
                        .accessibilityLabel("移除\(name)")
                    }
                    .modifier(BotDrop(key: key))
                    .hoverKey("tile-\(key)")
                    .contextMenu {
                        Button("上移") { store.moveBot(key, to: index - 1) }.disabled(index == 0)
                        Button("下移") { store.moveBot(key, to: index + 1) }.disabled(index >= count - 1)
                        Divider()
                        Button("移到最前") { store.moveBot(key, to: 0) }.disabled(index == 0)
                        Button("移除") { store.setBot(key, on: false) }
                    }
            } else {
                face
            }
        }
        .animation(Motion.hover, value: targeted || hover)
    }
}

/// 还没放 bot 的空位（设备上最多几个一目了然）
private struct BotSlot: View {
    var body: some View {
        RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
            .strokeBorder(C.cardEdge, style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            .frame(height: BotTile.h)
            .overlay(Text("空位").font(.system(size: 11)).foregroundStyle(C.fg2))
            .accessibilityHidden(true)
    }
}

/// 「其他 bot」的一格：头像 + 名字 + 右边 ＋。点一下加到设备上的最后；放满时变灰
private struct BotPick: View {
    let bot: BotItem
    private var store: PanelStore { PanelStore.shared }
    var body: some View {
        let full = store.botsFull
        let hover = !full && store.hover == "pick-\(bot.key)"
        Button { if !full { store.setBot(bot.key, on: true) } } label: {
            HStack(spacing: Space.m) {
                BotAvatar(color: bot.color, size: 32)
                Text(bot.name).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1)
                Spacer(minLength: Space.s)
                Image(systemName: "plus").font(.system(size: 12, weight: .medium)).foregroundStyle(C.fg2)
            }
            .padding(.horizontal, Space.m)
            .frame(height: 52)
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(hover ? C.hover : C.fill.opacity(0.5)))
            .contentShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
        }
        .buttonStyle(PressScale())
        .opacity(full ? 0.35 : 1)
        .hoverKey("pick-\(bot.key)")
        .animation(Motion.hover, value: hover)
        .accessibilityLabel(full ? "\(bot.name)（已满）" : "添加\(bot.name)")
    }
}

/// 拖过来放下：把拖着的那个挪到这一行的位置
private struct BotDrop: ViewModifier {
    let key: String?
    func body(content: Content) -> some View {
        if let key {
            content.dropDestination(for: String.self) { items, _ in
                guard let dragged = items.first, dragged != key else { return false }
                PanelStore.shared.moveBot(dragged, onto: key)
                return true
            } isTargeted: { on in
                let s = PanelStore.shared
                if on { s.botDropTarget = key } else if s.botDropTarget == key { s.botDropTarget = nil }
            }
        } else {
            content
        }
    }
}

/// 一句话的空状态 / 提示。字号 12：DESIGN.md 字号表里「一句话说明、空状态」那一档
// MARK: 事件

// 12-03 改版：和总览同宽（1240）。筛选 → 今天 4 个数（按选中的设备算）→ 每天一张多层卡（标题 = 日期，底栏 = 当天几条、几个问题）
struct EventsPage: View {
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        let onlyBad = store.eventFilter == "bad"
        // 选中的设备不在列表里了（被移除）：当成「所有设备」，免得下拉写着所有设备、实际还在按那台筛
        let src = store.devices.contains { $0.id == store.eventDevice } ? store.eventDevice : nil
        let srcName = store.devices.first { $0.id == src }?.name
        let scoped = Monitor.shared.events.filter { src == nil || $0.src == src }
        let list = scoped.filter { !onlyBad || $0.bad }
        let days = Dictionary(grouping: list) { Calendar.current.startOfDay(for: Date(timeIntervalSince1970: $0.ts)) }
            .sorted { $0.key > $1.key }
        let w = store.overviewWidth
        let wide = w >= 860
        // Lazy：只画滚到的那几天。事件存 30 天，一天能有两百多条，全画出来页面会越来越卡
        LazyVStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { store.overviewWidth = $0 }
            HStack(alignment: .bottom, spacing: Space.s) {
                PageHead(title: "事件", sub: "")
                Segmented(items: [("all", "全部"), ("bad", "问题")], selection: store.eventFilter) { store.eventFilter = $0 }
                PopupMenu(current: srcName ?? "全部设备",
                          options: [("全部设备", { store.eventDevice = nil })] + store.devices.map { d in (d.name, { store.eventDevice = d.id }) },
                          width: 120)
            }
            kpis(scoped, wide: wide).padding(.top, Space.xl + Space.s)
            if days.isEmpty {
                EmptyNote(text: srcName.map { "\($0)近 30 天无\(onlyBad ? "问题" : "事件")" }
                        ?? (onlyBad ? "近 30 天无问题" : "无事件"))
                    .padding(.top, Lay.gap)
            }
            ForEach(days, id: \.key) { day, evs in
                let bad = evs.filter(\.bad).count
                Tray(title: dayTitle(day),
                     foot: ("\(evs.count) 条", bad == 0 ? Text("没有问题") : Text("\(bad)").foregroundColor(C.danger) + Text(" 个问题"))) {
                    EventList(events: evs.sorted { $0.ts > $1.ts }, compact: false, bare: true)
                }
                .padding(.top, Lay.gap)
            }
        }
    }

    /// 今天的 4 个数（按选中的设备）：事件、没接通、已自动修好、要处理。小图都是每小时一根
    @ViewBuilder private func kpis(_ evs: [Ev], wide: Bool) -> some View {
        let cal = Calendar.current
        let t0 = cal.startOfDay(for: Date()).timeIntervalSince1970, w7 = t0 - 6 * 86400
        let today = evs.filter { $0.ts >= t0 }, week = evs.filter { $0.ts >= w7 }
        let now = cal.component(.hour, from: Date())
        let fail: (Ev) -> Bool = { Monitor.wakeResult($0) == false }
        let fixed: (Ev) -> Bool = { ($0.fixed ?? "").hasPrefix("已") }
        let open: (Ev) -> Bool = { $0.bad && !fixed($0) }
        let wakes = today.filter { Monitor.wakeResult($0) != nil }
        let rate = wakes.isEmpty ? "—" : "\(Int((Double(wakes.count - today.filter(fail).count) / Double(wakes.count) * 100).rounded()))%"
        let w = store.overviewWidth
        let bars = Lay.kpiBars(cardWidth: wide ? (w - 3 * Lay.gap) / 4 : (w - Lay.gap) / 2)
        let k: [AnyView] = [
            AnyView(KpiCard(label: "今天事件", value: "\(today.count)", unit: "条", bars: bars,
                            foot: ("叫醒 \(wakes.count) 次", Text("通话 \(today.filter { $0.text == "通话结束" }.count) 次"))) {
                HourBars(values: Self.hours(today), now: now, n: bars) }),
            AnyView(KpiCard(label: "今天未接通", value: "\(today.filter(fail).count)", unit: "次", bars: bars,
                            foot: ("接通率 \(rate)", Text("近 7 天 \(week.filter(fail).count) 次"))) {
                HourBars(values: Self.hours(today.filter(fail)), now: now, n: bars, color: C.chartMid, nowTintsBar: false) }),   // 红只给「需要处理」
            AnyView(KpiCard(label: "已自动修复", value: "\(today.filter(fixed).count)", unit: "次", bars: bars,
                            foot: (today.filter { $0.bad }.isEmpty ? "无异常" : "修复率 \(Int((Double(today.filter(fixed).count) / Double(today.filter { $0.bad }.count) * 100).rounded()))%", Text("近 7 天 \(week.filter(fixed).count) 次"))) {
                HourBars(values: Self.hours(today.filter(fixed)), now: now, n: bars) }),
            AnyView(KpiCard(label: "需要处理", value: "\(today.filter(open).count)", unit: "个", bars: bars,
                            foot: (today.filter(open).isEmpty ? "无待处理" : "", Text("近 7 天 \(week.filter(open).count) 个"))) {
                HourBars(values: Self.hours(today.filter(open)), now: now, n: bars, color: C.danger, nowTintsBar: false) }),
        ]
        if wide {
            SpanRow(spans: [1, 1, 1, 1]) { k[0]; k[1]; k[2]; k[3] }.frame(height: Lay.kpiH)
        } else {
            VStack(spacing: Lay.gap) {
                HStack(spacing: Lay.gap) { k[0]; k[1] }.frame(height: Lay.kpiH)
                HStack(spacing: Lay.gap) { k[2]; k[3] }.frame(height: Lay.kpiH)
            }
        }
    }

    /// 每小时几条
    static func hours(_ l: [Ev]) -> [Int] {
        var h = [Int](repeating: 0, count: 24)
        for e in l { h[Calendar.current.component(.hour, from: Date(timeIntervalSince1970: e.ts))] += 1 }
        return h
    }

    private func dayTitle(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M 月 d 日"
        let cal = Calendar.current
        let prefix = cal.isDateInToday(d) ? "今天 · " : cal.isDateInYesterday(d) ? "昨天 · " : ""
        return prefix + f.string(from: d)
    }
}

/// 一组事件：时间、来源（设备头像 / 红点）、内容、右边时长或绿色小标
struct EventList: View {
    let events: [Ev]
    let compact: Bool
    var bare = false      // 已经在一张卡里了，不再画自己的白底

    var body: some View {
        if events.isEmpty {
            EmptyNote(text: "无事件", bare: bare)
        } else if bare {
            VStack(spacing: 0) {
                ForEach(Array(events.enumerated()), id: \.element.id) { i, e in
                    if i > 0 { Rectangle().fill(C.line).frame(height: 1).padding(.horizontal, Lay.inPad) }
                    row(e)
                }
            }
        } else {
            GroupCard {
                ForEach(events) { e in row(e) }
            }
        }
    }

    /// 时间列的格式器：全页共用一个（原来每行新建一个）
    static let hm: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm"; return f }()

    private func row(_ e: Ev) -> some View {
        let f = Self.hm
        return HStack(spacing: 12) {
            Text(f.string(from: Date(timeIntervalSince1970: e.ts))).font(.system(size: 13).monospacedDigit()).foregroundStyle(C.fg2)
                .frame(width: 42, alignment: .leading)
            HStack(spacing: 6) {
                if e.srcKind.isEmpty { Dot(color: e.bad && !(e.fixed ?? "").hasPrefix("已") ? C.danger : C.fg3) }
                else { DevAvatar(kind: e.displayKind, online: true, size: 16) }
                Text(e.displayName).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1)
            }
            .frame(width: 104, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(compact ? [e.displayText, e.displayDetail].compactMap { $0 }.joined(separator: " · ") : e.displayText)
                    .font(.system(size: 13)).foregroundStyle(e.bad && !(e.fixed ?? "").hasPrefix("已") ? C.danger : C.fg)   // 已修好的不再标红
                    .lineLimit(compact ? 1 : nil)
                if !compact, let d = e.displayDetail { Text(d).font(.system(size: 11)).foregroundStyle(C.fg2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // 结果胶囊和总览「最近事件」同一套说法、同一个 Pill（12-05 统一：自动修的 = 已自动修复 橙，自己好的 = 已恢复 绿，没修好 = 需要处理 红）
            if e.displayFixed != nil || e.bad, let p = RecentEventsCard.describe(e).1 {
                Pill(text: p, kind: RecentEventsCard.describe(e).2)
            } else if let v = e.value {
                Text(Self.dur(v, call: e.text == "通话结束")).font(.system(size: 13).monospacedDigit()).foregroundStyle(C.fg2)
            }
        }
        .padding(.horizontal, bare ? Lay.inPad : Lay.headX).padding(.vertical, Space.m)   // 在卡里 14、自己一张卡 18：字都离外框 18
        .frame(minHeight: Lay.listRow)
    }

    static func dur(_ s: Double, call: Bool) -> String {
        if !call { return String(format: "%.1f 秒", s) }
        let n = Int(s.rounded())
        return n >= 60 ? "\(n / 60) 分 \(String(format: "%02d", n % 60)) 秒" : "\(n) 秒"
    }
}

// MARK: 设备

// 12-03 改版：不再像设置页（一组组左名右值），和总览同一套多层卡、4 列栅格。
// 大状态卡（整行）→ 这台设备自己的 4 个数（和总览数字卡同一个骨架）→ 操作方式 + 硬件两列并排
struct DevicePage: View {
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        let d = store.curDev
        let w = store.overviewWidth
        let wide = w >= 860
        VStack(alignment: .leading, spacing: 0) {
            // 量可用宽度，和总览同一个办法、同一个值（两页同宽）
            Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { store.overviewWidth = $0 }
            PageHead(title: "设备", sub: "")
            if !store.snap.pending.isEmpty || !store.snap.trusted.isEmpty {
                SecHead(title: "设备授权")
                DeviceRequests()
            }
            if let d {
                DeviceHero(dev: d, wide: wide).padding(.top, Space.xl + Space.s)
                kpis(d, wide: wide).padding(.top, Lay.gap)
                let guide = DeviceGuide.of(d)
                if wide {
                    SpanRow(spans: [2, 2]) {
                        ControlsCard(guide: guide)
                        HardwareCard(dev: d)
                    }
                    .frame(height: Self.lowerH(guide)).padding(.top, Lay.gap)
                } else {
                    ControlsCard(guide: guide).frame(height: Self.lowerH(guide)).padding(.top, Lay.gap)
                    HardwareCard(dev: d).frame(height: Self.lowerH(guide)).padding(.top, Lay.gap)
                }
                FaceGallery(current: Face.state(of: d)).padding(.top, Lay.gap)
            } else {
                // 一台设备都没有：只写一句，不画一整页「—」
                ResumeSetup().padding(.top, Space.xl + Space.s)
            }
        }
    }

    /// 这台设备今天的 4 个数（和总览数字卡同一套，只算这台的事件）
    @ViewBuilder private func kpis(_ d: Dev, wide: Bool) -> some View {
        let mon = Monitor.shared
        let t = mon.stats(dayOffset: 0, device: d.id), y = mon.stats(dayOffset: 1, device: d.id)
        let w = store.overviewWidth
        let bars = Lay.kpiBars(cardWidth: wide ? (w - 3 * Lay.gap) / 4 : (w - Lay.gap) / 2)
        let k = OverviewPage.kpiViews(t, y, bars: bars, device: d.id)
        if wide {
            SpanRow(spans: [1, 1, 1, 1]) { k[0]; k[1]; k[2]; k[3] }.frame(height: Lay.kpiH)
        } else {
            VStack(spacing: Lay.gap) {
                HStack(spacing: Lay.gap) { k[0]; k[1] }.frame(height: Lay.kpiH)
                HStack(spacing: Lay.gap) { k[2]; k[3] }.frame(height: Lay.kpiH)
            }
        }
    }

    /// 下面两张卡同高：按行数多的那张算（硬件 6 行；操作方式 N 行 + 设备上的设置两行）
    static func lowerH(_ g: DeviceGuide.G) -> CGFloat {
        let ctl = g.rows.count + (g.settings.map { $0.1.isEmpty ? 1 : 2 } ?? 0)
        return Lay.listH(rows: max(6, ctl)) - Lay.listHead + (g.settings == nil || ctl < 6 ? 0 : TrayKV.wrapExtra)
    }
}

/// 大状态卡（12-03 晚，用户：间距放大后右边太空 → 数字放大、补信息）：
/// 左边大头像 + 名字 17 + 状态胶囊 + 这一状态多久了；右边 4 个数（Space Mono 28，`Lay.factNum`）均分剩下的宽度，竖线隔开。
private struct DeviceHero: View {
    let dev: Dev
    let wide: Bool
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        let now = store.snap.now
        let st = dev.reachable ? store.devStatus(dev) : "离线"
        let side = store.overviewWidth >= 1100   // 4 个数放名字右边要这么宽；不够就放到下面一整排
        Tray(title: "当前状态",
             foot: ("", Text("最后更新 ") + Text(dev.updatedAt > 0 ? Fmt.clock(dev.updatedAt) : "—").foregroundColor(C.fg))) {
            VStack(alignment: .leading, spacing: Space.xl) {
                HStack(alignment: .center, spacing: Space.xl) {
                    DevAvatar(kind: dev.kind, online: dev.reachable, size: 112, state: Face.state(of: dev))
                    VStack(alignment: .leading, spacing: Space.s) {
                        HStack(alignment: .center, spacing: Space.m) {
                            Text(dev.name).font(.system(size: 17, weight: .medium)).foregroundStyle(C.fg).lineLimit(1)
                            Pill(text: st, kind: dev.reachable ? .ok : .plain)
                        }
                        let sub = subline(now: now, st: st)
                        if !sub.isEmpty { Text(sub).font(.system(size: 13)).monospacedDigit().foregroundStyle(C.fg2).lineLimit(1) }
                    }
                    .frame(minWidth: 180, alignment: .leading)
                    if side { facts(now: now).padding(.leading, Space.l) }
                }
                if !side { facts(now: now) }
            }
            .padding(.horizontal, Lay.inPad).padding(.vertical, Space.xl)
        }
        .fixedSize(horizontal: false, vertical: true)   // 按内容高，不被页面撑高
        .accessibilityElement(children: .combine)
    }

    /// 名字下面一行：这个状态多久了（待机 18 分钟 / 在听…），离线写上次在线
    private func subline(now: Double, st: String) -> String {
        guard dev.reachable else { return dev.lastContact > 0 ? "上次在线 \(Fmt.ago(now - dev.lastContact))" : "从未连接" }
        let face = Face.label(Face.state(of: dev))
        if dev.mode == "idle", dev.idleSince > 0 { return "已待机 \(Self.span(now - dev.idleSince))" }
        return face == st ? "" : face
    }

    /// 4 个数：上次通话（多长）、上次连接、已开机（多久）、Wi‑Fi 信号
    private func facts(now: Double) -> some View {
        let inf = dev.info
        let call = Monitor.shared.events.first { $0.src == dev.id && $0.text == "通话结束" }
        let conn = Double(inf["connected_at"] ?? "")
        let boot = Double(inf["ota_at"] ?? "")
        let rssi = inf["rssi"].flatMap(Int.init)
        let callV = call?.value.map(Self.dur)
        let up = boot.map { Self.dur(now - $0) }
        return HStack(alignment: .top, spacing: 0) {
            fact("上次通话", callV?.0, callV?.1, call.map { "\(Self.hm($0.ts)) · \(Fmt.ago(now - $0.ts))" })
            divider
            fact("上次连接", conn.map(Self.hm), nil, conn.map { Fmt.ago(now - $0) })
            divider
            fact("已开机", up?.0, up?.1, boot.map { "\(Self.hm($0)) 开机" })
            divider
            fact("Wi‑Fi 信号", rssi.map(String.init), rssi == nil ? nil : "dBm", rssi == nil ? nil : Self.signal(inf["rssi"]))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var divider: some View { Rectangle().fill(C.line).frame(width: 1).padding(.horizontal, Space.xl) }

    private func fact(_ label: String, _ value: String?, _ unit: String?, _ sub: String?) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(label).font(.system(size: 11)).foregroundStyle(C.fg2)
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                NumFont.number(value ?? "—", size: Lay.factNum, kerning: -1).foregroundStyle(value == nil ? C.fg3 : C.fg)
                    .lineLimit(1).padding(.leading, -Lay.numInkX / 2)
                if value != nil, let unit { Text(unit).font(.system(size: 13)).foregroundStyle(C.fg2) }
            }
            .fixedSize()
            Text(sub ?? " ").font(.system(size: 11)).monospacedDigit().foregroundStyle(C.fg2).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func hm(_ ts: Double) -> String {
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ts))
    }
    /// 时长 → (数, 单位)：不到 1 分钟按秒，不到 1 小时按分，不到 2 天按小时（一位小数），再长按天
    static func dur(_ sec: Double) -> (String, String) {
        if sec < 60 { return ("\(Int(sec.rounded()))", "秒") }
        if sec < 3600 { return ("\(Int((sec / 60).rounded()))", "分钟") }
        if sec < 172800 { return (String(format: "%.1f", sec / 3600), "小时") }
        return ("\(Int((sec / 86400).rounded()))", "天")
    }
    /// 「18 分钟」「2 小时」
    static func span(_ sec: Double) -> String { let d = dur(sec); return "\(d.0) \(d.1)" }
    /// 信号强弱一句话（-50 以上很好，-67 以上正常，再低偏弱）
    static func signal(_ s: String?) -> String {
        guard let v = s.flatMap(Int.init) else { return " " }
        return v >= -50 ? "很好" : v >= -67 ? "正常" : "偏弱"
    }
}

/// 一张卡里的一行：左名右值（列表卡同一个行高、分隔线）
private struct TrayKV: View {
    let key: String
    let value: String
    var wrap = false   // 值长（设置项）时允许折成两行，行高跟着变（卡高已多留 wrapExtra）
    var fill = false   // 占满卡里剩下的高度（只给「设置项」：其他行固定 48，两张卡横线对齐）
    static let wrapExtra: CGFloat = 20
    /// 折行只在「、」后面断：每一项的字之间插 U+2060（不断开），免得「模型」被拆成「模 / 型」（12-05）
    static func keepWords(_ v: String) -> String {
        v.components(separatedBy: "、").map { $0.map(String.init).joined(separator: "\u{2060}") }.joined(separator: "、")
    }
    var body: some View {
        HStack(alignment: wrap ? .firstTextBaseline : .center, spacing: Space.m) {
            Text(key).font(.system(size: 13)).foregroundStyle(C.fg).lineLimit(1).fixedSize()
            Spacer(minLength: Space.m)
            Text(wrap ? Self.keepWords(value) : value).font(.system(size: 13)).monospacedDigit().foregroundStyle(C.fg2)
                .lineLimit(wrap ? 2 : 1).truncationMode(.middle).multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.vertical, wrap ? 13 : 0)
        .frame(minHeight: Lay.listRow, maxHeight: fill ? .infinity : nil)
    }
}

/// 操作方式：每行一个动作；最后两行是设备上的设置（只能在设备上改）
private struct ControlsCard: View {
    let guide: DeviceGuide.G
    var body: some View {
        // 12-03 晚：两张卡都有底栏、行按卡高均分（原来行少的那张底下空一截）
        Tray(title: "操作方式", foot: ("设置仅可在设备上更改", Text(""))) {
            VStack(spacing: 0) {
                ForEach(Array(guide.rows.enumerated()), id: \.offset) { i, r in
                    if i > 0 { listLine }
                    TrayKV(key: r.0, value: r.1)
                }
                if let set = guide.settings {
                    listLine
                    TrayKV(key: "设置项", value: set.0, wrap: true, fill: true)
                    if !set.1.isEmpty {
                        listLine
                        TrayKV(key: "更改方式", value: set.1)
                    }
                }
            }
            .padding(.horizontal, Lay.inPad)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// 硬件：开机时上报的那些
private struct HardwareCard: View {
    let dev: Dev
    static let date: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M 月 d 日 HH:mm"; return f }()
    var body: some View {
        let inf = dev.info
        let rows: [(String, String)] = [
            ("设备 ID", dev.id),
            ("型号", inf["model"] ?? "—"),
            ("固件版本", inf["version"] ?? "—"),
            ("固件更新于", inf["ota_at"].flatMap(Double.init).map { Self.date.string(from: Date(timeIntervalSince1970: $0)) } ?? "—"),
            ("芯片", inf["chip"] ?? "—"),
            ("Flash", inf["flash_mb"].map { "\($0) MB" } ?? "—"),   // 12-06：拆开两行 + 加更新时间，补满原来 IP 下面空着的半张卡
            ("Wi‑Fi", inf["ssid"] ?? "—"),
            ("IP 地址", inf["ip"] ?? "—"),
        ]
        Tray(title: "硬件", foot: ("开机时上报", Text(""))) {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    if i > 0 { listLine }
                    TrayKV(key: r.0, value: r.1)
                }
            }
            .padding(.horizontal, Lay.inPad)
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// 每种设备怎么用（照各自固件，照各台固件）
enum DeviceGuide {
    struct G { let sub: String; let rows: [(String, String)]; let settings: (String, String)? }
    @MainActor static func of(_ d: Dev) -> G {
        let grok = PanelStore.shared.snap.provider == "grokcall"
        let wake = ("说“\(Onboarding.wakeWord)”", "叫醒并接通")   // StopWatch / superbot：12-06 起 Alexa
        if (d.info["model"] ?? "").lowercased().contains("superbot") {
            // superbot：外接左右键 = StopWatch 左右键，板上 BOOT 也当左键；照固件 stopwatch_ui.cc（12-03 晚核对，没有振动、声音两项）
            // 12-06 照 superbot 交接文档「主页操作」：0.5 秒选 bot 已去掉，长按 3 秒 = 无障碍模式；Seed 只有一个助手，左右滑换颜色
            return G(sub: "", rows: [
                wake,
                ("按左键", "接通或挂断"),
                ("轻点屏幕", "接通或挂断"),
                ("左右滑动", grok ? "切换 bot" : "换颜色"),
                ("从上往下滑动", "进入设置"),
                ("按住右键 1 秒", "进入或退出设置"),
                ("按住左键 3 秒", "打开或关闭无障碍模式"),
            ], settings: ("休眠显示、亮度、熄屏、音量、时间格式、模型、Wi‑Fi、还原", "点按更改，上下滑动切换"))
        }
        switch d.kind {
        case "round":
            return G(sub: "", rows: [
                ("说“Jarvis”", "叫醒并接通"),   // 圆屏固件还是 Jarvis（暂停，没换）
                ("按 BOOT 键", "接通或挂断"),
                ("按住 BOOT 键 1 秒", "进入或退出设置"),
                ("轻点屏幕", "无操作"),
            ], settings: ("表情、时间、天气、亮度、熄屏、音量", "进入设置后短按更改"))
        case "watch":
            // 照固件 stopwatch_ui.cc（12-03 晚核对）。语音唤醒现在关着，跟首次引导同一个开关
            // 12-06 照 StopWatch 交接文档：拖动眼睛跟手已去掉；Seed 只有一个助手，长按左键只亮名字、左右滑换颜色
            return G(sub: "", rows: (Onboarding.wakeWordOn ? [wake] : []) + [
                ("按左键", "接通或挂断"),
                ("轻点屏幕", "接通或挂断"),
                grok ? ("按住左键 0.5 秒", "选择 bot") : ("按住左键 0.5 秒", "显示助手名称"),
                ("左右滑动", grok ? "切换 bot" : "换颜色"),
                ("从上往下滑动", "进入设置"),
                ("按住右键 1 秒", "进入或退出设置"),
            ], settings: ("休眠显示、亮度、熄屏、音量、振动、时间格式、模型、声音（Seed）、Wi‑Fi、还原", "左键更改，右键切换下一项"))
        case "stackchan":
            return G(sub: "", rows: [
                wake,
                ("轻点屏幕", "接通或挂断"),
                ("摸头", "开心并点头"),
                ("按侧面电源键", "开关机"),
            ], settings: nil)
        default:
            return G(sub: "", rows: [wake], settings: nil)
        }
    }
}

extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}

/// 设备页「表情」：设备屏幕上的 30 个表情（每个一帧，不动），设备现在这个描黑框（12-03，替换原来按旧动画包试播的表情卡）
private struct FaceGallery: View {
    let current: String
    var body: some View {
        Tray(title: "表情") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.s)], spacing: Space.s) {
                ForEach(Face.names, id: \.0) { n in
                    let on = n.0 == current
                    VStack(spacing: Space.s) {
                        ZStack {
                            Circle().fill(Color.black).overlay(Circle().strokeBorder(C.cardEdge, lineWidth: 1))
                            FaceEyes(state: n.0)
                        }
                        .frame(width: 56, height: 56)
                        Text(n.1).font(.system(size: 12)).foregroundStyle(on ? C.fg : C.fg2).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, Space.m)
                    .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(on ? C.fg : .clear, lineWidth: 1.5))   // 选中 = 只描边，不垫灰（12-05 统一）
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(n.1).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(Lay.inPad)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}


extension Ev {
    /// 来源名：设备按 ID 查现在的名字（事件里存的是当时的名字，比如 Stack-chan 接入前记成「设备 5d:64」）
    @MainActor var displayName: String {
        PanelStore.shared.devices.first { $0.id == src }?.name ?? srcName
    }
    @MainActor var displayKind: String {
        PanelStore.shared.devices.first { $0.id == src }?.kind ?? srcKind
    }
}

// MARK: 事件文案（存储的关键词不动，统计靠它们；显示时统一成新文案，旧记录也一样）
extension Ev {
    // 键 = 事件里存下来的原话（统计、分类靠它，永远不改）；值 = 现在显示的说法（12-03 起按苹果简体中文界面写法）
    private static let textMap: [String: String] = [
        "叫醒，接通 Grok Bot": "叫醒并接通", "叫醒后没接通": "叫醒后未接通",
        "后台服务器没在运行": "服务器未运行", "服务器没有运行": "服务器未运行", "服务器没运行": "服务器未运行",
        "Grok Bot 没打开": "Grok Bot 未打开", "Grok Bot 没有打开": "Grok Bot 未打开",
        "没有虚拟声卡 BlackHole": "未安装虚拟声卡 BlackHole", "缺少虚拟声卡 BlackHole": "未安装虚拟声卡 BlackHole",
        "没装虚拟声卡 BlackHole": "未安装虚拟声卡 BlackHole",
        "没有辅助功能权限": "需要辅助功能权限", "没有麦克风权限": "需要麦克风权限",
        "接线出了问题": "Grok Bot 通话出错", "接线出错": "Grok Bot 通话出错",
        "主 bot 找不到了": "找不到主 bot",
    ]
    private static let detailMap: [String: String] = [
        "Grok Bot 那边挂断（你说挂断，或 Jarvis 自己挂）": "Grok Bot 挂断",
        "这边结束（板子说再见或没人说话）": "设备挂断", "设备结束了通话": "设备挂断",
        "15 秒没等到 Grok Bot 接听": "Grok Bot 15 秒内未接听", "Grok Bot 在 15 秒内没有接听": "Grok Bot 15 秒内未接听",
        "Grok Bot 15 秒没接听": "Grok Bot 15 秒内未接听",
        "自动修复没成功，要手动处理": "需要处理", "需要手动处理": "需要处理",
        "另一台设备通话中": "另一台设备正在通话",
    ]
    private static let fixedMap: [String: String] = [
        "已自动重开": "已重新打开", "已自动重启": "已重启", "正在自动重开…": "正在重新打开…", "正在自动重启…": "正在重启…",
    ]
    var displayText: String {
        if let m = Self.textMap[text] { return m }
        if text.hasPrefix("超过 "), text.hasSuffix(" 小时没连上") { return String(text.dropFirst(3)).replacingOccurrences(of: " 小时没连上", with: " 小时未连接") }   // 旧：超过 12 小时没连上
        for old in [" 小时没连上", " 小时未连接"] where text.hasSuffix(old) { return text.replacingOccurrences(of: old, with: " 小时未连接") }
        return text
    }
    var displayDetail: String? { detail.map { d in Self.prettyRecover(Self.detailMap[d] ?? d.replacingOccurrences(of: "接线", with: "Grok Bot 通话")) } }
    /// 「6837 秒后恢复」→「1 小时 53 分钟后恢复」；句号后不再接「 · 」。只改显示，存下来的原话不动（是统计的键）
    static func prettyRecover(_ d: String) -> String {
        var d = d.replacingOccurrences(of: "。 · ", with: "。")
        guard let r = d.range(of: #"(\d+) 秒后恢复"#, options: .regularExpression),
              let n = Int(d[r].prefix { $0.isNumber }) else { return d }
        let t = n < 60 ? "\(n) 秒" : n < 3600 ? "\(n / 60) 分钟" : n % 3600 < 60 ? "\(n / 3600) 小时" : "\(n / 3600) 小时 \(n % 3600 / 60) 分钟"
        d.replaceSubrange(r, with: "\(t)后恢复")
        return d
    }
    var displayFixed: String? { fixed.map { Self.fixedMap[$0] ?? $0 } }
}

/// 弹窗里的输入框 / 列表框：field 底 + 细边 + 圆角 8
private struct FieldBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).fill(C.field))
            .overlay(RoundedRectangle(cornerRadius: Radius.card, style: .continuous).strokeBorder(C.fieldEdge, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

// MARK: 对话记录（12-04）

/// 我说了什么、助手答了什么。按天看（服务器存 30 天），一通一张多层卡，新的在上。只有 Seed-Realtime 有文字
struct ChatsPage: View {
    private var store: PanelStore { PanelStore.shared }
    static let hms: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss"; return f }()

    var body: some View {
        let today = PanelStore.dayKey.string(from: Date())
        let day = store.chatDay ?? today
        let dev = store.chatDevice
        let lines = store.chatLines.filter { dev == nil || $0.device == dev }
        let calls = ChatCall.group(lines).reversed()
        // 设备选项：已知设备 + 这天记录里出现过、现在不在列表里的
        var devOpts: [(String, String)] = store.devices.map { ($0.id, $0.name) }
        for l in store.chatLines where !l.device.isEmpty && !devOpts.contains(where: { $0.0 == l.device }) {
            devOpts.append((l.device, l.deviceName.isEmpty ? "设备" : l.deviceName))
        }
        let devName = devOpts.first { $0.0 == dev }?.1
        var days = store.chatDays
        if !days.contains(where: { $0.date == today }) { days.insert((today, 0), at: 0) }

        return LazyVStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .bottom, spacing: Space.s) {
                PageHead(title: "对话记录", sub: "")
                PopupMenu(current: Self.dayTitle(day),
                          options: days.map { d in ("\(Self.dayTitle(d.date))（\(d.count) 句）", { store.setChatDay(d.date == today ? nil : d.date) }) },
                          width: 150)
                PopupMenu(current: devName ?? "全部设备",
                          options: [("全部设备", { store.chatAll = true; store.chatPick = nil })] + devOpts.map { d in (d.1, { store.chatAll = false; store.chatPick = d.0 }) },
                          width: 120)
            }
            if store.snap.provider != "seed" {
                Text("当前模型是 Grok Bot，对话不会记录在这里，请在 Grok Bot 里查看。只记录 Seed-Realtime 的对话。")
                    .font(.system(size: 12)).foregroundStyle(C.fg2)
                    .padding(.top, Space.s)
            }
            Group {
                if let e = store.chatError {
                    EmptyNote(text: e)
                } else if store.chatLoaded && calls.isEmpty {
                    EmptyNote(text: devName.map { "\($0)这天无对话" } ?? "这天无对话")
                }
            }
            .padding(.top, Space.xl + Space.s)
            ForEach(Array(calls.enumerated()), id: \.element.id) { i, call in
                ChatCallCard(call: call, showDevice: dev == nil)
                    .padding(.top, i == 0 ? Space.xl + Space.s : Lay.gap)
            }
        }
    }

    /// 今天 / 昨天 / 12 月 2 日
    static func dayTitle(_ key: String) -> String {
        guard let d = PanelStore.dayKey.date(from: key) else { return key }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "今天" }
        if cal.isDateInYesterday(d) { return "昨天" }
        let f = DateFormatter(); f.locale = Locale(identifier: "zh_CN"); f.dateFormat = "M 月 d 日"
        return f.string(from: d)
    }
}

/// 一通对话：标题 = 开始时间 · 设备，白卡里一句一行（说话人 / 原话 / 标记 / 时间），底栏 = 几句、用时
private struct ChatCallCard: View {
    let call: ChatCall
    let showDevice: Bool
    private var store: PanelStore { PanelStore.shared }

    var body: some View {
        let hm = EventList.hm.string(from: Date(timeIntervalSince1970: call.start))
        let mins = Int(((call.end - call.start) / 60).rounded())
        let me = store.snap.mem.userName.isEmpty ? "我" : store.snap.mem.userName
        let bot = store.snap.mem.botName
        Tray(title: showDevice && !call.deviceName.isEmpty ? "\(hm) · \(call.deviceName)" : hm,
             foot: ("\(call.lines.count) 句", Text(mins < 1 ? "不到 1 分钟" : "约 \(mins) 分钟"))) {
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(call.lines) { l in
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Text(l.user ? me : bot)
                            .font(.system(size: 13, weight: l.user ? .medium : .regular))
                            .foregroundStyle(l.user ? C.fg : C.fg2)
                            .lineLimit(1)
                            .frame(width: 56, alignment: .leading)
                        Text(l.text)
                            .font(.system(size: 13)).foregroundStyle(l.user ? C.fg : C.fg2)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !l.tag.isEmpty {
                            Text(l.tag).font(.system(size: 11)).foregroundStyle(C.fg2)
                                .padding(.horizontal, 7).padding(.vertical, 1)
                                .background(Capsule().fill(C.fill))
                        }
                        Text(ChatsPage.hms.string(from: Date(timeIntervalSince1970: l.ts)))
                            .font(.system(size: 11).monospacedDigit()).foregroundStyle(C.fg2)
                    }
                }
            }
            .padding(.horizontal, Lay.inPad).padding(.vertical, Space.l)
        }
    }
}
