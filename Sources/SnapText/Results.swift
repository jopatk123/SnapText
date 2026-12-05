import AppKit
import Combine
import SnapTextCore
import SwiftUI
import Translation

@MainActor
final class ResultState: ObservableObject {
    enum Phase { case text, translating, translated, failed }
    let blocks: [LocatedText]
    let target: Locale.Language
    @Published var phase: Phase
    @Published var original: String
    @Published var translations: [String] = []
    @Published var failure: String?
    @Published var canOverlay = false
    @Published var isOverlay = false
    @Published var compact = false
    @Published var copied = false
    var onTranslated: (() -> Void)?
    var onToggleOverlay: (() -> Void)?
    var onClose: (() -> Void)?
    var onResize: ((Bool) -> Void)?

    init(blocks: [LocatedText], translate: Bool, targetCode: String) {
        self.blocks = blocks
        target = Locale.Language(identifier: targetCode)
        phase = translate ? .translating : .text
        original = blocks.map(\.text).joined(separator: "\n\n")
    }

    func translate(using session: TranslationSession) async {
        guard phase == .translating else { return }
        do {
            let batch = blocks.enumerated().map { index, block in
                TranslationSession.Request(sourceText: block.text.replacingOccurrences(of: "\n", with: " "),
                                           clientIdentifier: String(index))
            }
            let result = try await session.translations(from: batch)
            try Task.checkCancellation()
            var output = Array(repeating: "", count: blocks.count)
            for item in result {
                if let id = item.clientIdentifier, let index = Int(id), output.indices.contains(index) {
                    output[index] = item.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
            guard !output.contains(where: \.isEmpty) else {
                failure = "部分段落未返回译文，识别原文仍可复制。"
                phase = .failed
                return
            }
            translations = output
            phase = .translated
            onTranslated?()
        } catch is CancellationError {
            // Dismissing the window cancels its translation task.
        } catch {
            guard !Task.isCancelled else { return }
            failure = "无法完成系统翻译。请检查语言是否受支持、语言包是否已下载，或改选另一目标语言。"
            phase = .failed
        }
    }

    func showCompact(_ value: Bool) {
        guard value != compact else { return }
        compact = value
        onResize?(value)
    }

    func copy(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        NSPasteboard.general.clearContents()
        copied = NSPasteboard.general.setString(text, forType: .string)
    }
}

struct ResultView: View {
    @ObservedObject var state: ResultState
    @State private var showOriginal = false
    @State private var draft = ""
    private var translated: String { state.translations.joined(separator: "\n\n") }

    var body: some View {
        if state.compact { compactControls }
        else { details }
    }

    private var compactControls: some View {
        HStack(spacing: 8) {
            Image(systemName: "translate")
                .foregroundStyle(.teal)
                .accessibilityHidden(true)
            Button(state.isOverlay ? "看原图" : "看译图") { state.onToggleOverlay?() }
            Button("双语详情") { state.showCompact(false) }
            Spacer(minLength: 4)
            Button(state.copied ? "已复制" : "复制译文") { state.copy(translated) }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
            Button { state.onClose?() } label: { Image(systemName: "xmark") }
                .accessibilityLabel("关闭")
                .buttonStyle(.borderless)
                .keyboardShortcut(.escape, modifiers: [])
        }.padding(.horizontal, 12).padding(.vertical, 9)
            .controlSize(.small)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 9) {
                Image(systemName: state.phase == .text ? "text.viewfinder" : "translate")
                    .foregroundStyle(.teal)
                    .font(.system(size: 20, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.phase == .text ? "截图取字" : "截图翻译").font(.headline)
                    Text("SnapText · 内容在本机处理").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("关闭") { state.onClose?() }
                    .buttonStyle(.borderless)
                    .keyboardShortcut(.escape, modifiers: [])
            }
            Divider()
            if state.phase == .text {
                TextEditor(text: $draft)
                    .font(.body.monospaced())
                    .scrollContentBackground(.hidden)
                    .padding(7)
                    .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel("识别文字")
            } else {
                if state.phase == .translating {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("正在本机翻译。首次使用可能需要下载语言包。").foregroundStyle(.secondary)
                    }
                }
                if let failure = state.failure {
                    Label(failure, systemImage: "exclamationmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                if state.phase == .translated {
                    Picker("显示", selection: $showOriginal) {
                        Text("译文").tag(false)
                        Text("原文").tag(true)
                    }.pickerStyle(.segmented)
                }
                ScrollView {
                    Text(state.phase == .translated && !showOriginal ? translated : state.original)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }.background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack {
                if state.canOverlay {
                    Button("回到截图") {
                        if !state.isOverlay { state.onToggleOverlay?() }
                        state.showCompact(true)
                    }
                }
                Spacer()
                if state.copied { Text("已复制").font(.caption).foregroundStyle(.secondary) }
                if state.phase == .translated {
                    Button("复制原文") { state.copy(state.original) }
                }
                Button(state.phase == .translated ? "复制译文" : "复制文字") {
                    state.copy(state.phase == .text ? draft :
                               state.phase == .translated ? translated : state.original)
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(.teal)
            }
        }
        .padding(16)
        .onAppear { draft = state.original }
    }
}

/// A mounted task lets the system offer its native language-pack download UI.
struct TranslationResultView: View {
    @ObservedObject var state: ResultState
    var body: some View {
        ResultView(state: state)
            .translationTask(source: nil, target: state.target) { session in
                await state.translate(using: session)
            }
    }
}

struct ProcessingView: View {
    var cancel: () -> Void
    var body: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text("正在处理选区…")
            Spacer()
            Button("取消", action: cancel)
                .keyboardShortcut(.escape, modifiers: [])
        }
        .font(.callout)
        .padding(.horizontal, 13)
        .padding(.vertical, 8)
    }
}
