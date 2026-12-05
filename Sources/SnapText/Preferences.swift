import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class Preferences: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published var shortcuts: [Action: Shortcut] = [:]
    @Published var failed: Set<Action> = []
    @Published var message = ""
    @Published var loginStatus = SMAppService.mainApp.status
    @Published var previewOCR: Bool { didSet { defaults.set(previewOCR, forKey: "previewOCR") } }
    @Published var prefersOverlay: Bool { didSet { defaults.set(prefersOverlay, forKey: "prefersOverlay") } }
    @Published var targetLanguage: String { didSet { defaults.set(targetLanguage, forKey: "targetLanguage") } }
    var hasRequestedCapture: Bool {
        get { defaults.bool(forKey: "hasRequestedCapture") }
        set { defaults.set(newValue, forKey: "hasRequestedCapture") }
    }

    init() {
        previewOCR = UserDefaults.standard.bool(forKey: "previewOCR")
        prefersOverlay = UserDefaults.standard.object(forKey: "prefersOverlay") as? Bool ?? true
        targetLanguage = UserDefaults.standard.string(forKey: "targetLanguage") ?? "zh-Hans"
        for action in Action.allCases {
            if let data = defaults.data(forKey: "shortcut." + String(action.rawValue)),
               let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data) {
                shortcuts[action] = shortcut
            }
        }
    }

    func shortcut(_ action: Action) -> Shortcut { shortcuts[action] ?? action.defaultShortcut }

    func set(_ shortcut: Shortcut, for action: Action) {
        shortcuts[action] = shortcut
        defaults.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut." + String(action.rawValue))
    }

    func setLogin(_ enable: Bool) {
        do {
            if enable { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            message = SMAppService.mainApp.status == .requiresApproval ?
                "请在「系统设置 → 通用 → 登录项」中允许 SnapText。" : ""
        } catch {
            message = "无法更改登录项。请将应用移到「应用程序」后再试。"
        }
        loginStatus = SMAppService.mainApp.status
    }
}

struct SettingsView: View {
    @ObservedObject var preferences: Preferences
    let record: (Action) -> Void
    let reset: () -> Void
    let dismiss: () -> Void

    private let languages = [
        ("zh-Hans","简体中文"), ("zh-Hant","繁體中文"), ("en","English"),
        ("ja","日本語"), ("ko","한국어"), ("fr","Français"), ("de","Deutsch"),
        ("es","Español"), ("it","Italiano"), ("pt","Português")
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("SnapText", systemImage: "text.viewfinder")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.teal)
            Text("截图不落盘，取字与翻译在 Mac 上完成。")
                .font(.callout)
                .foregroundStyle(.secondary)
            Form {
                Section("识别与翻译") {
                    Toggle("截图取字后预览并编辑", isOn: $preferences.previewOCR)
                    Toggle("安全放得下时优先原位显示译文", isOn: $preferences.prefersOverlay)
                    Picker("目标语言", selection: $preferences.targetLanguage) {
                        ForEach(languages, id: \.0) { language in Text(language.1).tag(language.0) }
                    }
                }
                Section("快捷键") {
                    ForEach(Action.allCases, id: \.rawValue) { action in
                        HStack {
                            Text(action.title)
                            Spacer()
                            if preferences.failed.contains(action) {
                                Image(systemName: "exclamationmark.circle")
                                    .foregroundStyle(.orange).accessibilityLabel("快捷键不可用")
                            }
                            Button(preferences.shortcut(action).label) { record(action) }
                                .accessibilityLabel("更改" + action.title + "快捷键")
                        }
                    }
                    Button("恢复默认") { reset() }
                }
                Section("系统") {
                    Toggle("登录时打开 SnapText", isOn: Binding(
                        get: { preferences.loginStatus == .enabled || preferences.loginStatus == .requiresApproval },
                        set: { preferences.setLogin($0) }))
                    if preferences.loginStatus == .requiresApproval { Text("等待系统设置批准登录项。") }
                }
            }.formStyle(.grouped)
            HStack {
                Text(preferences.message).font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(18)
    }
}

struct NoticeView: View {
    let title: String
    let message: String
    let canOpenSettings: Bool
    let settings: () -> Void
    let dismiss: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: "viewfinder").font(.headline).foregroundStyle(.teal)
            Text(message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                if canOpenSettings { Button("打开系统设置", action: settings) }
                Spacer()
                Button("好", action: dismiss).keyboardShortcut(.defaultAction)
            }
        }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }
}
