import Foundation

@main
enum SetupTests {
    static func main() {
        let home = "/Users/test"
        precondition(SetupCheck.inApplications("/Applications/Jarvis.app", home: home))
        precondition(SetupCheck.inApplications(home + "/Applications/Jarvis.app", home: home))
        for path in ["/Volumes/Jarvis/Jarvis.app", "/Applications-old/Jarvis.app", home + "/Downloads/Jarvis.app"] {
            precondition(!SetupCheck.inApplications(path, home: home))
        }
        let enabled = "Firewall is enabled. (State = 1)"
        precondition(SetupCheck.firewall(state: "", rule: "") == .unknown)
        precondition(SetupCheck.firewall(state: enabled, rule: "") == .unknown)
        precondition(SetupCheck.firewall(state: "disabled", rule: "") == .off)
        precondition(SetupCheck.firewall(state: "enabled (State = 2)", rule: "") == .blocked)
        precondition(SetupCheck.firewall(state: enabled, rule: "not permitted to receive") == .blocked)
        precondition(SetupCheck.firewall(state: enabled, rule: "is permitted to receive") == .allowed)
        func event(_ role: String, _ time: Double, _ device: String = "AA", _ call: String = "1", _ tag: String = "") -> [String: Any] {
            ["ts": time, "role": role, "device": device, "session": call, "tag": tag]
        }
        func trial(_ events: [[String: Any]]) -> TrialProgress { .seed(events, device: "aa", since: 100) }
        let reply = event("assistant", 102)
        let question = event("user", 101)
        precondition(trial([]) == .ready)
        precondition(trial([event("user", 100), reply]) == .ready)
        precondition(trial([event("user", 101, "BB"), reply]) == .ready)
        precondition(trial([reply, question]) == .heard)
        precondition(trial([question, event("assistant", 102, "BB")]) == .heard)
        precondition(trial([question, event("assistant", 102, "AA", "2")]) == .heard)
        precondition(trial([question, event("assistant", 102, "AA", "1", "被打断")]) == .heard)
        precondition(trial([event("user", 101, "AA", ""), reply]) == .ready)
        precondition(trial([event("user", 101, "AA", "1", "不是主人"), reply]) == .ready)
        precondition(trial([event("user", 101, "AA", "1", "录声纹"), reply]) == .ready)
        precondition(trial([question, event("assistant", 102, "AA", "1", "秒回")]) == .replied)
        precondition(trial([question, reply]) == .replied)
        print("5 install location, 6 firewall and 12 call checks passed")
    }
}
