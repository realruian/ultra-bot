// 主窗口：原生后台（RootView）铺满整个窗口（系统透明工具栏压在上面，见 WindowChrome），没满足的前提浮在窗口底部。
// 2026-11-30 起不再套网页；视觉照原来定稿的网页后台（DESIGN.md）。

import SwiftUI

struct MainView: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    private var model: AppModel { AppModel.shared }

    var body: some View {
        Group {
            if PanelStore.shared.onboarding {
                OnboardingView()
            } else if !PanelStore.shared.onboardDecided {
                C.bg   // 启动后一两秒：还在看要不要显示首次引导
            } else if model.serverReachable {
                RootView()
            } else {
                ContentUnavailableView {
                    Label("服务器未运行", systemImage: "bolt.horizontal.circle")
                } actions: {
                    let busy = Ops.shared.busy("server")
                    Button(busy ? "正在重启…" : "重启服务器") { model.perform(.restartServer) }
                        .buttonStyle(.borderedProminent)
                        .tint(C.fg)
                        .disabled(busy)
                    if let why = Ops.shared.failure("server") {
                        Text(why).font(.system(size: 12)).foregroundStyle(C.danger).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(C.bg)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .onAppear { Appearance.apply() }
        .task {
            // 首次引导：走完过就直接进后台；没走完过等服务器数据（设备、主 bot）到了再决定，最多等 4 秒
            if Onboarding.done { PanelStore.shared.onboardDecided = true; return }
            PanelStore.shared.start()
            await PanelStore.shared.loadBots()
            for _ in 0..<8 where !PanelStore.shared.devices.contains(where: { $0.reachable }) { try? await Task.sleep(for: .milliseconds(500)) }
            Onboarding.decide()
        }
        .background(WindowChromeHook())
        .overlay(alignment: .top) {   // 顶部那一行：双击缩放 / 拖动窗口（红黄绿在更上层，不受影响）
            // 必须自己 ignoresSafeArea：overlay 里的内容按工具栏安全区（66）往下排，原来落在 66–118，
            // 盖住了页面顶部的按钮（12-03 Bot 页「保存」「还原」鼠标点不动，辅助功能能按）
            TitlebarArea().frame(height: Space.toolbarRow).frame(maxWidth: .infinity)
                .frame(maxHeight: .infinity, alignment: .top)
                .ignoresSafeArea()
        }
        .overlay(alignment: .bottom) {
            let shown = model.problems.filter { $0.id != "server" || model.serverReachable }
            if !shown.isEmpty && !PanelStore.shared.onboarding && PanelStore.shared.onboardDecided {
                ProblemList(problems: shown)
                    .padding(.leading, model.serverReachable ? 240 + Space.page : Space.page)   // 有侧栏时让开它（240 宽）；服务器没运行那页没有侧栏
                    // 量出自己多高，页面底部让出这么多：原来压住 Bot 页最下面几行开关、事件最后几条，滚到底也点不到
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { PanelStore.shared.bottomInset = $0 + Space.page }
                    .onDisappear { PanelStore.shared.bottomInset = 0 }
                    .padding([.trailing, .bottom], Space.page)
                    .transition(.asymmetric(insertion: reduce ? .opacity : .opacity.combined(with: .offset(y: 8)), removal: .opacity))   // 进来从下往上，走时只淡出
            }
        }
        .animation(Motion.out(0.25), value: model.problems.map(\.id))
        .onReceive(NotificationCenter.default.publisher(for: .reloadPanel)) { _ in PanelStore.shared.reload() }
    }
}

/// 没满足的前提，每条带一个修复按钮（白色圆角卡片，和网页里的卡片一样）
private struct ProblemList: View {
    let problems: [Check]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(problems) { p in
                HStack(alignment: .center, spacing: 12) {
                    Circle().fill(Color(red: 0.85, green: 0.27, blue: 0.24)).frame(width: 8, height: 8)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.title).font(.system(size: 13, weight: .medium))
                        if !p.detail.isEmpty {
                            Text(p.detail).font(.system(size: 12)).foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        // 点了修复按钮但没修成：在这一条下面写原因（原来点了没反应）
                        if let key = opKey(p.fix), let why = Ops.shared.failure(key) {
                            Text(why).font(.system(size: 12)).foregroundStyle(C.danger).textSelection(.enabled)
                        }
                    }
                    Spacer(minLength: 12)
                    if let label = fixLabel(p.fix) {
                        let busy = p.fix == .restartServer && Ops.shared.busy("server")
                        Button(busy ? "正在重启…" : label) { AppModel.shared.perform(p.fix) }
                            .buttonStyle(.borderedProminent)
                            .buttonBorderShape(.capsule)
                            .tint(C.fg)
                            .controlSize(.small)
                            .disabled(busy)
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .floating()
    }

    private func opKey(_ fix: Check.Fix) -> String? {
        switch fix { case .restartServer: "server"; case .openGrokBot: "grok"; default: nil }
    }

    private func fixLabel(_ fix: Check.Fix) -> String? {
        switch fix {
        case .openGrokBot: return "打开 Grok Bot"
        case .restartServer: return "重启服务器"
        case .accessibility: return "打开“系统设置”"
        case .microphone: return "允许访问"
        case .calendar: return "允许访问"
        case .chooseMainBot: return "选择主 bot"
        case .none: return nil
        }
    }
}
