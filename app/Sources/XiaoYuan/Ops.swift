// 改东西的动作统一给反馈（12-03 用户：「这么简单的一个提示都没做好」）。
// 规则：点了马上显示「正在…」，按钮变灰不能连点；成功显示「✓ 已…」2 秒后淡出；失败红字写原因，留到下次再点。
// 新加会改东西的按钮都走这里：Ops.shared.run(key, …) { 真正干活，失败就 throw } + 旁边放 OpStatus(key)。

import Foundation
import Observation
import SwiftUI

/// 失败原因（直接显示给用户，写成短句）
struct OpFailure: Error { let msg: String }

@MainActor
@Observable
final class Ops {
    static let shared = Ops()
    enum Phase: Equatable { case running(String), done(String), failed(String) }

    private(set) var phases: [String: Phase] = [:]
    private var tokens: [String: Int] = [:]

    func phase(_ key: String) -> Phase? { phases[key] }
    func busy(_ key: String) -> Bool { if case .running = phases[key] { return true }; return false }
    func failure(_ key: String) -> String? { if case .failed(let m) = phases[key] { return m }; return nil }

    /// 把这个动作的提示清掉（比如用户又动了别的）
    func clear(_ key: String) { tokens[key, default: 0] += 1; phases[key] = nil }

    /// 不用等的失败（比如没装 Grok Bot）：直接显示原因
    func fail(_ key: String, _ msg: String) { tokens[key, default: 0] += 1; phases[key] = .failed(msg) }

    func run(_ key: String, running: String, done: String, _ work: @escaping @MainActor () async throws -> Void) {
        guard !busy(key) else { return }
        tokens[key, default: 0] += 1
        let t = tokens[key]!
        phases[key] = .running(running)
        Task { @MainActor in
            do {
                try await work()
                guard tokens[key] == t else { return }
                phases[key] = .done(done)
                try? await Task.sleep(for: .seconds(2))
                if tokens[key] == t { phases[key] = nil }
            } catch {
                guard tokens[key] == t else { return }
                phases[key] = .failed(Net.reason(error))
            }
        }
    }
}

/// 发给本机服务器、看回应
enum Net {
    /// 失败原因写成一句话
    static func reason(_ error: Error) -> String {
        if let f = error as? OpFailure { return f.msg }
        if (error as? URLError)?.code == .timedOut { return "服务器无响应" }
        if error is URLError { return "服务器未运行" }
        return error.localizedDescription
    }

    /// POST JSON，不是 200 就 throw（原来的 post 发出去就不管，失败了界面悄悄跳回原值）
    @discardableResult
    static func post(_ path: String, _ body: [String: Any], timeout: TimeInterval = 5) async throws -> [String: Any] {
        var req = URLRequest(url: panelBase.appending(path: path))
        req.httpMethod = "POST"
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            // 服务器回的是一句原因（短的纯文字）就照它说，不然只报状态码（12-06）
            let why = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if !why.isEmpty, why.count <= 120, !why.hasPrefix("<") { throw OpFailure(msg: why) }
            throw OpFailure(msg: "服务器出错（\(code)）")
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }
}

/// 动作旁边那一小段状态字：正在…（灰）/ ✓ 已…（灰，2 秒淡出）/ 失败原因（红）。没事时不占宽度
struct OpStatus: View {
    let key: String
    var body: some View {
        let p = Ops.shared.phase(key)
        HStack(spacing: Space.xs) {
            switch p {
            case .running(let s): Text(s)
            case .done(let s): Image(systemName: "checkmark").font(.system(size: 11, weight: .medium)); Text(s)
            case .failed(let s): Text(s).foregroundStyle(C.danger)
            case nil: EmptyView()
            }
        }
        .font(.system(size: 12)).foregroundStyle(C.fg2)
        .lineLimit(1).fixedSize()
        .animation(Motion.out(0.2), value: p)
        .accessibilityElement(children: .combine)
    }
}
