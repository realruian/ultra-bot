import SwiftUI

/// 确认操作只传服务器给的本次请求编号。WebSocket 凭证不进面板。
struct DevicePermission: Identifiable {
    let id: String
    let device: String
    init?(_ row: [String: Any]) {
        guard let id = row["id"] as? String, let mac = row["device"] as? String else { return nil }
        self.id = id
        device = mac.uppercased()
    }
}

extension PanelStore {
    func changeDeviceAccess(_ row: DevicePermission, allow: Bool) {
        if !allow {
            let alert = NSAlert()
            alert.messageText = "解除设备授权？"
            alert.informativeText = "\(row.device) 将断开连接。下次使用需要重新允许。"
            alert.addButton(withTitle: "取消")
            alert.addButton(withTitle: "解除授权")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
        }
        Ops.shared.run("deviceAccess", running: "正在更新…", done: allow ? "已允许，等待重连" : "已解除") {
            _ = try await Net.post("api/panel/action", ["action": allow ? "allow_device" : "forget_device", "id": row.id])
        }
    }

    func toggleOption(_ action: String, on: Bool) {
        Ops.shared.run(action, running: "正在保存…", done: "已保存") {
            _ = try await Net.post("api/panel/action", ["action": action, "enabled": on])
        }
    }
}

struct DeviceRequests: View {
    var setup = false
    private var store: PanelStore { .shared }

    var body: some View {
        let pending = store.snap.pending
        let trusted = store.snap.trusted
        VStack(alignment: .leading, spacing: Space.s) {
            if !pending.isEmpty {
                GroupCard {
                    ForEach(pending) { request in
                        SettingRow(title: "新设备 · \(request.device)",
                                   desc: store.onboarding ? "热点名称的尾号可能与此编号不同。" : "仅允许你刚开机的设备。连接后可使用语音服务和已开启的电脑操作。") {
                            PillButton(title: "允许连接") {
                                if store.onboarding { store.obTarget = request.device }
                                store.changeDeviceAccess(request, allow: true)
                            }
                                .disabled(Ops.shared.busy("deviceAccess"))
                                .accessibilityLabel("允许设备 \(request.device) 连接")
                        }
                    }
                }
            }
            if !setup && !trusted.isEmpty {
                GroupCard {
                    ForEach(trusted) { row in
                        SettingRow(title: "已允许 · \(row.device)", desc: "设备重连时自动验证") {
                            PillButton(title: "解除授权") { store.changeDeviceAccess(row, allow: false) }
                                .disabled(Ops.shared.busy("deviceAccess"))
                                .accessibilityLabel("解除设备 \(row.device) 的授权")
                        }
                    }
                }
            }
            OpStatus(key: "deviceAccess")
        }
    }
}

struct ResumeSetup: View {
    var body: some View {
        let paused = Onboarding.paused || !Onboarding.done
        GroupCard {
            SettingRow(title: paused ? "继续设置 Jarvis" : "连接 Ultra Bot",
                       desc: paused ? "保留了上次的进度。可继续配网、确认设备或试通话。" : "设置 Wi-Fi、确认连接并测试声音。") {
                PillButton(title: paused ? "继续设置" : "连接设备") {
                    Onboarding.start(at: paused ? nil : .mac)
                }
            }
        }
    }
}
