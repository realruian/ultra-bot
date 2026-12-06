// swift-tools-version:5.10
// 「小圆」桌面 App：小圆当 Grok Bot 总管家语音通话的耳朵和嘴。
// 没有完整 Xcode，用 SwiftPM 构建，build.sh 打包成 小圆.app。
import PackageDescription

let package = Package(
    name: "XiaoYuan",
    platforms: [.macOS("26.0")],   // SwiftUI 原生 WebView 从 macOS 26 起有
    targets: [
        // 接线核心：截 Grok Bot 的声音、往 BlackHole 放声音、按名字点按钮、本机桥
        .target(name: "BridgeCore"),
        // App：窗口里是网页后台，顶部状态图标，设置，开机自启；带调试命令
        // 设备原表情：superbot 的 gb_face.cc 原样拷来（Sources/GBFace/README.md）
        .target(name: "GBFace"),
        .executableTarget(name: "XiaoYuan", dependencies: ["BridgeCore", "GBFace"]),
    ],
    swiftLanguageVersions: [.v5],
    cxxLanguageStandard: .cxx17
)
