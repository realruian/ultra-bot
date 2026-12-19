import SwiftUI

/// 读取 App 内的离线上手指南。
struct SetupGuide: View {
    private struct Chapter: Identifiable {
        let id: String
        var paragraphs: [String] = []
    }
    private static let chapters: [Chapter] = {
        guard let url = Bundle.main.url(forResource: "打开前先看", withExtension: "txt"),
              let source = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var result: [Chapter] = []
        for p in source.components(separatedBy: "\n\n") {
            let line = p.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if result.isEmpty || line.dropFirst(2).first == "　" { result.append(Chapter(id: line)) }
            else { result[result.count - 1].paragraphs.append(line) }
        }
        return result
    }()

    var body: some View {
        ScrollViewReader { reader in
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Text("上手指南").font(.title2.weight(.medium))
                    Spacer()
                    Menu("前往步骤") {
                        ForEach(Self.chapters.dropFirst()) { chapter in
                            Button(chapter.id) { reader.scrollTo(chapter.id, anchor: .top) }
                        }
                    }.fixedSize()
                }
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.xl) {
                        ForEach(Self.chapters) { chapter in
                            VStack(alignment: .leading, spacing: Space.m) {
                                Text(chapter.id).font(.system(size: 17, weight: .medium)).accessibilityAddTraits(.isHeader)
                                ForEach(chapter.paragraphs, id: \.self) { p in
                                    if let split = p.range(of: "https://"), let url = URL(string: String(p[split.lowerBound...])) {
                                        Link(String(p[..<split.lowerBound]), destination: url)
                                    } else {
                                        Text(p).font(.system(size: 13)).lineSpacing(Space.xs)
                                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                                    }
                                }
                            }.id(chapter.id)
                        }
                    }.padding(.bottom, Space.xl).frame(maxWidth: .infinity, alignment: .leading)
                }
            }.padding(Space.xl).foregroundStyle(C.fg).background(C.bg)
        }
        .frame(minWidth: Onb.col, minHeight: Onb.col)
    }
}

struct OpenSetupGuide: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("Jarvis 上手指南") {
            openWindow(id: "guide")
            NSApp.activate()
        }
    }
}
