import Foundation

typealias Recovery = ServiceRecovery
func check(_ expected: Recovery, legacy: Recovery.Job = .absent, bundled: Recovery.Job = .absent, installer: Bool = false, moved: Bool = false, installing: Bool = false, disabled: Bool = false, conflict: Bool = false, warming: Bool = false) {
    let state = Recovery.decide(moved: moved, installing: installing, hasInstaller: installer, legacy: legacy,
                                bundled: bundled, disabled: disabled, conflict: conflict, warmingUp: warming)
    precondition(state == expected)
    precondition((!state.isWaiting) == (state.action != nil))
    precondition(!state.automatic || (state == .loadLegacy || state == .restart))
}
@main
enum RecoveryTests {
    static func main() {
        check(.permission(legacy: true), legacy: .approval)
        check(.permission(legacy: false), bundled: .approval)
        check(.installing, installer: true, installing: true)
        check(.moveApp, installer: true, moved: true)
        check(.install, installer: true)
        check(.missing)
        check(.manual, bundled: .inactive, disabled: true)
        check(.register, bundled: .inactive)
        check(.loadLegacy, legacy: .inactive, installer: true)
        check(.restart, legacy: .loaded)
        check(.starting, bundled: .loaded, warming: true)
        check(.conflict, legacy: .loaded, conflict: true)
        check(.restart, bundled: .loaded)
        let valid = Data(#"{"now_ts":1,"devices":[],"realtime":{"provider":"seed"}}"#.utf8)
        precondition(Recovery.isPanel(valid,code:200))
        precondition(!Recovery.isPanel(valid,code:500))
        precondition(!Recovery.isPanel(Data("OK".utf8),code:200))
        precondition(!Recovery.isPanel(Data("{}".utf8),code:200))
        print("13 recovery scenarios and 4 panel checks passed")
    }
}
