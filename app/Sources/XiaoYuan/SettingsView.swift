// 软件设置（独立窗口，⌘, / 侧栏左下角齿轮 / 菜单栏「设置…」）：Jarvis 这个 App 自己的设置。
// 和侧栏「对话设置」分开：那边管 Jarvis 怎么工作，这边管软件本身。

import SwiftUI

struct SettingsView: View {
    @AppStorage("showMenuBarExtra") private var showMenuBarExtra = true
    @AppStorage(DockIcon.key) private var showDockIcon = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openWindow) private var openWindow
    private var model: AppModel { AppModel.shared }
    private var mon: Monitor { Monitor.shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                PageHead(title: "设置", sub: "")

                GroupCard {
                    SettingRow(title: "设备设置与排查", desc: "") {
                        OpStatus(key: "diagnostics")
                        PillButton(title: "拷贝诊断信息") { model.copyDiagnostics() }
                        PillButton(title: Onboarding.paused ? "继续设置" : "重新设置") {
                            dismiss()
                            Onboarding.start()
                            openWindow(id: "main")
                            NSApp.activate()
                        }
                    }
                }
                SecHead(title: "通用")   // 12-05：原来「外观」小节里只有一行也叫「外观」，并进这一组
                GroupCard {
                    SettingRow(title: "登录时打开 Jarvis", desc: "后台静默启动", warn: model.loginItemError) {
                        BlackSwitch(isOn: model.launchAtLogin, label: "登录时打开 Jarvis") { model.launchAtLogin = $0 }
                    }
                    if model.loginItemStatus == .requiresApproval {
                        SettingRow(title: "需要在“系统设置”中允许", desc: "前往“系统设置”>“通用”>“登录项”，然后打开 Jarvis。") {
                            PillButton(title: "打开“登录项”设置") { model.openLoginItemsSettings() }
                        }
                    }
                    // 程序坞和菜单栏至少留一个：都关了就找不到 App 了，所以只剩一个开着时它不能关
                    SettingRow(title: "在程序坞显示 Jarvis", desc: "") {
                        BlackSwitch(isOn: showDockIcon, label: "在程序坞显示 Jarvis") { showDockIcon = $0; DockIcon.apply($0) }
                            .disabled(!showMenuBarExtra).opacity(showMenuBarExtra ? 1 : 0.4)
                            .help(showMenuBarExtra ? "" : "需要先在菜单栏显示")   // 不加说明行：加了窗口会跳高
                    }
                    SettingRow(title: "在菜单栏显示 Jarvis", desc: "") {
                        BlackSwitch(isOn: showMenuBarExtra, label: "在菜单栏显示 Jarvis") { showMenuBarExtra = $0 }
                            .disabled(!showDockIcon).opacity(showDockIcon ? 1 : 0.4)
                            .help(showDockIcon ? "" : "需要先在程序坞显示")
                    }
                    SettingRow(title: "外观", desc: "") {
                        Segmented(items: Appearance.allCases.map { ($0.rawValue, $0.title) }, selection: PanelStore.shared.appearance.rawValue) { v in
                            if let a = Appearance(rawValue: v) { PanelStore.shared.appearance = a; Appearance.apply(a) }
                        }
                    }
                }
                SecHead(title: "更多功能与权限")
                SetupExtras(openGrok: {
                    dismiss()
                    Onboarding.prepareGrok()
                    openWindow(id: "main")
                    NSApp.activate()
                }, showNotify: false)
                SecHead(title: "通知")
                GroupCard {
                    // 系统设置里关了 Jarvis 的通知：开关开着也弹不出来，要说清楚（原来不看授权结果）
                    SettingRow(title: "出现问题时通知", desc: "",
                               warn: mon.notify && mon.notifyDenied ? "系统通知已关闭" : nil) {
                        if mon.notify && mon.notifyDenied {
                            PillButton(title: "打开“系统设置”") { mon.openNotificationSettings() }
                        }
                        BlackSwitch(isOn: mon.notify, label: "出现问题时通知") { mon.notify = $0 }
                    }
                    SettingRow(title: "设备离线通知", desc: "") {
                        PopupMenu(current: mon.offlineHours == 0 ? "不通知" : "\(mon.offlineHours) 小时",
                                  options: [0, 3, 12, 24].map { h in (h == 0 ? "不通知" : "\(h) 小时", { mon.offlineHours = h }) },
                                  width: 110)
                    }
                }
            }
            .padding(.horizontal, Space.page).padding(.bottom, Space.page)
        }
        .padding(.top, Space.pageTop)
        .frame(width: 560, height: min(800, (NSScreen.main?.visibleFrame.height ?? 800) - Space.xl))
        .background(C.bg)
        .ignoresSafeArea()
        .background(WindowChromeHook())
        // 从系统设置改完通知权限回来：重新看一次
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in mon.checkNotifyPermission() }
        .onAppear {
            Appearance.apply()
            mon.checkNotifyPermission()
            // 每次打开都居中在当前屏幕
            DispatchQueue.main.async { NSApp.windows.first { $0.identifier?.rawValue.hasPrefix("settings") == true }?.center() }
        }
    }
}
