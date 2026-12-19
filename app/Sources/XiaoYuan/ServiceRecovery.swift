import Foundation

/// 同一套检查供首次设置、主窗口和自动恢复使用。只有服务已获授权时才允许自动重试。
enum ServiceRecovery: Equatable {
    case starting, moveApp, install, installing, permission(legacy: Bool), register
    case loadLegacy, restart, conflict, missing, manual

    var title: String {
        switch self {
        case .starting: "正在连接服务器…"
        case .installing: "正在安装服务器…"
        case .moveApp: "请将 Jarvis 移到“应用程序”"
        case .install: "需要安装服务器"
        case .permission: "需要允许后台活动"
        case .register, .loadLegacy: "后台服务尚未启动"
        case .conflict: "其他服务正在使用 Jarvis 的端口"
        case .missing: "未找到服务器文件"
        case .manual: "后台服务已关闭"
        case .restart: "服务器无响应"
        }
    }

    var detail: String {
        switch self {
        case .starting: "首次启动需要加载语音模型，可能需要一两分钟。连接后会自动继续。"
        case .moveApp: "请退出 Jarvis，将它拖到“应用程序”文件夹，然后从那里重新打开。"
        case .install: "请确认磁盘有足够空间，然后重新安装内置服务器。"
        case .installing: "安装完成后会自动连接。请保持 Jarvis 打开。"
        case .permission(let legacy):
            legacy
                ? "请在“登录项与扩展”中允许 Jarvis 的后台任务。旧版可能显示为 zsh，同名项目请先核对来源。"
                : "请在“登录项与扩展”的“App 后台活动”中允许 Jarvis。"
        case .register, .loadLegacy: "服务器文件已就绪。启动后台服务后，Jarvis 会自动连接。"
        case .restart: "请检查连接或重新启动 Jarvis 服务器。"
        case .manual: "开启后，设备可通过这台 Mac 通话。"
        case .conflict: "本机端口 8003 返回了其他内容。请退出冲突的程序，然后重新检查。"
        case .missing: "请按 Ultra Bot 仓库 server 目录的说明启动本地服务器，再重新检查。"
        }
    }

    var action: String? {
        switch self {
        case .permission: "打开“登录项”设置"
        case .install: "重新安装"
        case .register, .loadLegacy, .manual: "启动服务器"
        case .restart: "重启服务器"
        case .conflict, .missing, .moveApp: "重新检查"
        case .starting, .installing: nil
        }
    }
    var isWaiting: Bool { self == .starting || self == .installing }
    var automatic: Bool { self == .restart || self == .loadLegacy }

    enum Job { case absent, approval, inactive, loaded }
    static func decide(moved: Bool, installing: Bool, hasInstaller: Bool, legacy: Job,
                       bundled: Job, disabled: Bool, conflict: Bool, warmingUp: Bool) -> Self {
        if moved { return .moveApp }
        if installing { return .installing }
        if legacy == .approval { return .permission(legacy: true) }
        if legacy == .absent && bundled == .approval { return .permission(legacy: false) }
        if conflict { return .conflict }
        if legacy == .inactive { return .loadLegacy }
        if legacy == .absent {
            if bundled == .absent { return hasInstaller ? .install : .missing }
            if disabled { return .manual }
            if bundled == .inactive { return .register }
        }
        return warmingUp ? .starting : .restart
    }

    static func isPanel(_ data: Data, code: Int) -> Bool {
        guard code == 200, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              json["devices"] is [Any], json["now_ts"] is NSNumber,
              let voice = json["realtime"] as? [String: Any] else { return false }
        return voice["provider"] is String
    }
}
