import SwiftUI

/// 只读出开关与录入状态。兼容还没有声纹模型的旧服务。
struct SeedVoiceprint {
    let enabled: Bool
    let enrolled: Bool

    init?(_ data: [String: Any]?) {
        guard let data, data["model_ready"] as? Bool == true,
              let enabled = data["on"] as? Bool,
              let enrolled = data["enrolled"] as? Bool else { return nil }
        self.enabled = enabled
        self.enrolled = enrolled
    }

    var detail: String {
        if !enabled { return enrolled ? "已暂停。声纹仍保存在这台 Mac 上。" : "未录入。开启后可在通话中录入声纹。" }
        if !enrolled { return "未录入。通话时说“记住我的声音”，再按提示说三句话。" }
        return "已录入。所有设备共用此声纹，以减少对旁人的回应。"
    }
}

struct VoiceprintRow: View {
    let voiceprint: SeedVoiceprint
    private let key = "voiceprint"

    var body: some View {
        SettingRow(title: "使用 Seed 声纹", desc: voiceprint.detail) {
            OpStatus(key: key)
            if voiceprint.enrolled {
                PillButton(title: "删除声纹…", action: confirmDeletion)
            }
            BlackSwitch(isOn: voiceprint.enabled, label: "使用 Seed 声纹") { enabled in
                Ops.shared.run(key, running: "正在保存…", done: "已保存") {
                    let reply = try await Net.post("api/panel/action", ["action": "set_voiceprint", "on": enabled])
                    guard reply["ok"] as? Bool == true else { throw OpFailure(msg: "无法保存") }
                }
            }
        }
        .disabled(Ops.shared.busy(key) || PanelStore.shared.serverOk != true)
    }

    private func confirmDeletion() {
        let alert = NSAlert()
        alert.messageText = "删除这台 Mac 上的声纹？"
        alert.informativeText = "所有设备将停止使用此声纹。要再次使用，需要重新录入。"
        alert.addButton(withTitle: "取消")
        alert.addButton(withTitle: "删除声纹").hasDestructiveAction = true
        guard alert.runModal() == .alertSecondButtonReturn else { return }
        Ops.shared.run(key, running: "正在删除…", done: "已删除") {
            let reply = try await Net.post("api/panel/action", ["action": "delete_voiceprint"])
            guard reply["ok"] as? Bool == true else { throw OpFailure(msg: "无法删除") }
        }
    }
}
