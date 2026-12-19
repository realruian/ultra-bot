// 顶部状态图标点开的菜单。macOS 27 起菜单项默认不显示图标（HIG：图标要少用），这里只放文字。

import SwiftUI

struct MenuContent: View {
    @Environment(\.openWindow) private var openWindow
    private var model: AppModel { AppModel.shared }

    var body: some View {
        Text(model.statusText)
        if model.problems.count > 1 {
            Text("另有 \(model.problems.count - 1) 个问题")
        }
        Divider()
        Button("打开 Jarvis") {
            openWindow(id: "main")
            NSApp.activate()
        }
        .keyboardShortcut("o")
        OpenSettingsButton()
        OpenSetupGuide()
        Divider()
        Button("退出 Jarvis") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
