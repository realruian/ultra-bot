// 服务器由谁管：
//   旧版：我们 Mac 上手写的 launchd 服务 com.local.xiaozhi-server（数据在 ~/Library/Application Support/xiaozhi）
//   安装包：~/Library/Application Support/Jarvis/server（build-server.sh 打的），由 Jarvis.app 注册成后台项
//           （SMAppService.agent，系统设置 → 通用 → 登录项里看得到、能关），开机自启、挂了 launchd 拉起；数据在 Jarvis/data
// 两个都用 8000 / 8003 端口，只能跑一个：旧版服务在的话不注册安装包的（我们 Mac 上照旧）。

import Foundation
import ServiceManagement

enum ServerHost {
    static let legacyLabel = "com.local.xiaozhi-server"
    static let agentLabel = "local.jarvis.server"
    static let agentPlist = "local.jarvis.server.plist"   // 在 Jarvis.app/Contents/Library/LaunchAgents/

    static var agent: SMAppService { SMAppService.agent(plistName: agentPlist) }

    private static let home = FileManager.default.homeDirectoryForCurrentUser
    static let bundledServer = home.appending(path: "Library/Application Support/Jarvis/server")
    static var bundledInstalled: Bool {
        FileManager.default.isExecutableFile(atPath: bundledServer.appending(path: "run.sh").path)
    }

    /// 旧版 launchd 服务有没有装着（不管在不在跑）
    static var legacyLoaded: Bool { launchctl(["print", "gui/\(getuid())/\(legacyLabel)"]) == 0 }

    static let legacyPlist = home.appending(path: "Library/LaunchAgents/\(legacyLabel).plist")
    static var legacyInstalled: Bool {
        guard let data = try? Data(contentsOf: legacyPlist),
              let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              plist["Label"] as? String == legacyLabel,
              let args = plist["ProgramArguments"] as? [String],
              args == ["/bin/zsh", home.appending(path: "Library/Application Support/xiaozhi/run-server.sh").path]
        else { return false }
        return FileManager.default.isExecutableFile(atPath: args[1])
    }

    static var useLegacy: Bool { legacyLoaded || (legacyInstalled && !bundledInstalled) }

    /// 未加载的本机服务与缺少安装文件是两回事。拒绝批准时交还系统设置处理。
    static func diagnosis(conflict: Bool, warmingUp: Bool) -> ServiceRecovery {
        if installError != nil && needsInstall { return .install }
        let loaded = legacyLoaded
        let legacy: ServiceRecovery.Job
        if loaded || (legacyInstalled && !bundledInstalled) {
            legacy = SMAppService.statusForLegacyPlist(at: legacyPlist) == .requiresApproval
                ? .approval : (loaded ? .loaded : .inactive)
        } else { legacy = .absent }
        let bundled: ServiceRecovery.Job
        if !bundledInstalled { bundled = .absent }
        else {
            switch agent.status {
            case .enabled: bundled = .loaded
            case .requiresApproval: bundled = .approval
            default: bundled = .inactive
            }
        }
        return .decide(moved: notInApplications, installing: installing, hasInstaller: embeddedServer != nil,
                       legacy: legacy, bundled: bundled, disabled: UserDefaults.standard.bool(forKey: "server.userDisabled"),
                       conflict: conflict, warmingUp: warmingUp)
    }

    static func startLegacy() throws {
        guard legacyInstalled else { throw OpFailure(msg: "未找到本机服务器的启动文件。") }
        guard SMAppService.statusForLegacyPlist(at: legacyPlist) != .requiresApproval else {
            throw OpFailure(msg: "请在“登录项与扩展”中允许后台活动。")
        }
        if legacyLoaded { return }
        let code = launchctl(["bootstrap", "gui/\(getuid())", legacyPlist.path])
        if code != 0 && !legacyLoaded { throw OpFailure(msg: "无法启动后台服务（\(code)）。请检查后台活动权限。") }
    }

    enum Mode: String { case legacy = "旧版 launchd 服务", bundled = "安装包（Jarvis 后台项）", none = "无" }
    static var mode: Mode {
        if useLegacy { return .legacy }
        if agent.status == .enabled || agent.status == .requiresApproval { return .bundled }
        return .none
    }

    /// 服务器的数据目录（跟着当前在用的那个走）。App 自己的事件记录也放这
    static var dataDir: URL {
        let d = !useLegacy && (bundledInstalled || embeddedServer != nil)
            ? home.appending(path: "Library/Application Support/Jarvis/data")
            : home.appending(path: "Library/Application Support/xiaozhi")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    /// 服务器日志（设置页显示）
    static var logPath: String {
        mode == .bundled ? "~/Library/Logs/Jarvis/xiaozhi-server.log" : "~/Library/Logs/xiaozhi-server.log"
    }

    /// 重启服务器（修复按钮、自动修）
    /// 返回 launchctl 的退出码，0 = 成功
    @discardableResult
    static func restart() -> Int32 {
        let label = mode == .bundled ? agentLabel : legacyLabel
        return launchctl(["kickstart", "-k", "gui/\(getuid())/\(label)"])
    }

    // MARK: 从 App 里装服务器（可选：App 自带 server，第一次打开自动装，不用人手放文件夹）

    /// App 里带的服务器（make-dmg.sh 打包时放进 Contents/Resources/server；平时 build.sh 不带）
    static var embeddedServer: URL? {
        guard let u = Bundle.main.resourceURL?.appending(path: "server"),
              FileManager.default.fileExists(atPath: u.appending(path: "run.sh").path) else { return nil }
        return u
    }
    private static func version(_ dir: URL) -> String? {
        (try? String(contentsOf: dir.appending(path: "VERSION"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// 正在装 / 上次装失败的原因（主线程读写，引导页显示）
    static var installing = false
    static var installError: String?

    /// App 没装在「应用程序」里（直接从 DMG 里打开、或被系统挪到临时位置）：后台项注册不了，要先拖进去
    static var notInApplications: Bool {
        let p = Bundle.main.bundlePath
        return p.hasPrefix("/Volumes/") || p.contains("/AppTranslocation/")
            || (embeddedServer != nil && !SetupCheck.inApplications(p, home: home.path))
    }

    /// 需要装：App 带了服务器、不是我们自己的 Mac（有旧版服务）、没装过或版本不同
    static var needsInstall: Bool {
        guard let src = embeddedServer, !useLegacy, !notInApplications else { return false }
        return !bundledInstalled || version(src) != version(bundledServer)
    }

    /// 后台拷到 ~/Library/Application Support/Jarvis/server：先拷到 server.new，再换名（换的时候旧服务器还在跑也没关系），
    /// 成功后注册或启动后台项。保留系统检疫属性，出错时不删除原有服务。
    static func installIfNeeded(done: @escaping (String) -> Void) {
        guard needsInstall, !installing, let src = embeddedServer else { return }
        installing = true; installError = nil
        let parent = bundledServer.deletingLastPathComponent()
        let tmp = parent.appending(path: "server.new"), old = parent.appending(path: "server.old")
        let wasEnabled = agent.status == .enabled
        DispatchQueue.global(qos: .userInitiated).async {
            let fm = FileManager.default
            var err: String?
            try? fm.createDirectory(at: parent, withIntermediateDirectories: true)
            try? fm.removeItem(at: tmp); try? fm.removeItem(at: old)
            if let bytes = try? parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage,
               bytes < 3_000_000_000 {
                err = "空间不足。请在 Mac 上留出至少 3 GB，再点“重新安装”。"
            } else if run("/usr/bin/ditto", [src.path, tmp.path]) != 0 { err = "无法拷贝服务器文件。请确认磁盘至少有 3 GB 可用空间。"; try? fm.removeItem(at: tmp) }
            else {
                try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tmp.path)
                if fm.fileExists(atPath: bundledServer.path) { try? fm.moveItem(at: bundledServer, to: old) }
                do {
                    try fm.moveItem(at: tmp, to: bundledServer)
                    try? fm.removeItem(at: old)
                } catch {
                    // 12-06 审查：换不进去就把旧的放回去（原来照删旧的，升级失败后一台都不剩），半截的新目录也清掉
                    err = "无法安装服务器：\(error.localizedDescription)"
                    if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: bundledServer.path) { try? fm.moveItem(at: old, to: bundledServer) }
                    try? fm.removeItem(at: tmp)
                }
            }
            DispatchQueue.main.async {
                installing = false; installError = err
                if let err { done(err); return }
                if wasEnabled {
                    if restart() == 0 { done("已更新并启动 Jarvis 服务器") }
                    else { done("后台文件已更新，请检查“登录项与扩展”并重新启动服务。") }
                }
                else { done("已安装 Jarvis 服务器（\(version(bundledServer) ?? "?")）；" + (ensureRegistered() ?? "")) }
            }
        }
    }

    /// App 启动时调：装了安装包、没有旧版服务、还没注册、用户没在设置里关过 → 注册。返回给日志的一句话（没做事返回 nil）
    @discardableResult
    static func ensureRegistered() -> String? {
        guard bundledInstalled else { return nil }
        if useLegacy || notInApplications { return nil }                       // 保留已有服务
        let key = "server.userDisabled"
        if UserDefaults.standard.bool(forKey: key) { return nil }
        switch agent.status {
        case .enabled: return nil
        case .requiresApproval: return "前往“系统设置”>“通用”>“登录项”，然后打开 Jarvis。"
        default:
            do { try agent.register(); return "已注册 Jarvis 服务器（\(agent.status == .enabled ? "已开启" : "等待批准")）" }
            catch { return "无法注册 Jarvis 服务器：\(error.localizedDescription)" }
        }
    }

    static func unregister() throws {
        UserDefaults.standard.set(true, forKey: "server.userDisabled")
        try agent.unregister()
    }

    static func register() throws {
        guard agent.status != .requiresApproval else { throw OpFailure(msg: "请在系统设置中允许后台活动。") }
        if agent.status != .enabled { try agent.register() }
        UserDefaults.standard.set(false, forKey: "server.userDisabled")
    }

    static func statusName(_ s: SMAppService.Status) -> String {
        switch s {
        case .notRegistered: return "未注册"
        case .enabled: return "已启用"
        case .requiresApproval: return "需要在“系统设置”>“通用”>“登录项”中允许"
        case .notFound: return "在 App 中找不到 plist"
        @unknown default: return "未知"
        }
    }

    /// 跑 launchctl 等它结束。用 posix_spawn + waitpid，不用 Process.waitUntilExit：后者会转主线程的 run loop，
    /// 启动时（Monitor.shared 还没建好）界面趁机开始画、又去要 Monitor.shared → 闪退（12-03 出过）
    @discardableResult
    private static func launchctl(_ args: [String]) -> Int32 { run("/bin/launchctl", args) }

    @discardableResult
    private static func run(_ path: String, _ args: [String]) -> Int32 {
        var fa: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&fa)
        defer { posix_spawn_file_actions_destroy(&fa) }
        posix_spawn_file_actions_addopen(&fa, 1, "/dev/null", O_WRONLY, 0)
        posix_spawn_file_actions_addopen(&fa, 2, "/dev/null", O_WRONLY, 0)
        let argv = ([path] + args).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, path, &fa, nil, argv, environ) == 0 else { return -1 }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) == -1 && errno == EINTR {}
        return (status & 0x7f) == 0 ? (status >> 8) & 0xff : -1
    }
}
