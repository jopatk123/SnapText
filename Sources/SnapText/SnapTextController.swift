import AppKit
import CoreGraphics
import ServiceManagement
import SnapTextCore
import SwiftUI

@MainActor
final class SnapTextController: NSObject, NSApplicationDelegate {
    private var status: NSStatusItem!
    private let selector = SelectionController()
    private var hotKeys: HotKeys?
    private var activeTask: Task<Void, Never>?
    private var pendingHUD: Task<Void, Never>?
    private var progressPanel: KeyPanel?
    private var result: KeyPanel?
    private var overlay: NSPanel?
    private var settingsPanel: KeyPanel?
    private var noticePanel: KeyPanel?
    private var restoreApp: NSRunningApplication?
    private var generation = UUID()
    private var captureActive = false
    private var recorder: Action?
    private var keyMonitor: Any?
    private let preferences = Preferences()

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: "SnapText")
        status.button?.toolTip = "SnapText"
        hotKeys = HotKeys { [weak self] action in self?.start(action) }
        for action in Action.allCases {
            let shortcut = preferences.shortcut(action)
            if hotKeys?.register(action, as: shortcut) != true {
                preferences.failed.insert(action)
            }
        }
        refreshMenu()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        clearSession(restoreFocus: false)
        stopRecording()
        hotKeys?.stop()
        NotificationCenter.default.removeObserver(self)
    }

    private func refreshMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let header = NSMenuItem(title: "SnapText · 本机处理", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        for action in Action.allCases {
            let shortcut = preferences.failed.contains(action) ? "快捷键不可用" : preferences.shortcut(action).label
            let item = NSMenuItem(title: action.title + "    " + shortcut,
                                  action: #selector(menuAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = Int(action.rawValue)
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "设置…", action: #selector(showSettings), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        let quit = NSMenuItem(title: "退出 SnapText", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        quit.target = NSApp
        menu.addItem(quit)
        status.menu = menu
    }

    @objc private func menuAction(_ item: NSMenuItem) {
        guard let action = Action(rawValue: UInt32(item.tag)) else { return }
        start(action)
    }

    @objc private func screensChanged() {
        if captureActive || activeTask != nil || result != nil { clearSession(restoreFocus: true) }
    }

    private func start(_ action: Action) {
        guard recorder == nil else { return }
        if captureActive { clearSession(restoreFocus: true); return }

        let previous = NSWorkspace.shared.frontmostApplication
        clearSession(restoreFocus: false)
        if previous?.processIdentifier != ProcessInfo.processInfo.processIdentifier { restoreApp = previous }
        guard CGPreflightScreenCaptureAccess() else {
            requestPermission()
            return
        }

        let token = generation
        captureActive = true
        NSApp.activate()
        selector.begin { [weak self] selection in
            guard let self, self.generation == token else { return }
            self.captureActive = false
            guard let selection else { self.clearSession(restoreFocus: true); return }
            self.capture(action, selection: selection, generation: token)
        }
    }

    private func capture(_ action: Action, selection: Selection, generation token: UUID) {
        scheduleHUD(selection: selection, generation: token)
        activeTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.generation == token {
                    self.activeTask = nil
                    self.hideHUD()
                }
            }
            do {
                let image = try await ScreenGrabber.capture(selection)
                try Task.checkCancellation()
                guard self.generation == token else { return }
                if action == .screenshot {
                    let representation = NSBitmapImageRep(cgImage: image)
                    guard let png = representation.representation(using: .png, properties: [:]) else {
                        self.notice("无法复制图片", "未能生成 PNG，剪贴板未改动。")
                        return
                    }
                    NSPasteboard.general.clearContents()
                    _ = NSPasteboard.general.setData(png, forType: .png)
                    self.clearSession(restoreFocus: true)
                    return
                }
                let blocks = try await OCR.recognize(image)
                try Task.checkCancellation()
                guard self.generation == token else { return }
                guard !blocks.isEmpty else {
                    self.notice("没有识别到文字", "请框选较清晰的文字区域。剪贴板未改动。")
                    return
                }
                if action == .ocr, !self.preferences.previewOCR {
                    NSPasteboard.general.clearContents()
                    _ = NSPasteboard.general.setString(blocks.map(\.text).joined(separator: "\n\n"), forType: .string)
                    self.clearSession(restoreFocus: true)
                    return
                }
                self.hideHUD()
                self.present(blocks: blocks, image: image, selection: selection, translate: action == .translate)
            } catch {
                guard !Task.isCancelled, self.generation == token else { return }
                let message = (error as? CaptureFailure)?.errorDescription ??
                    "请确认屏幕录制权限已开启，且选区未被系统保护。剪贴板未改动。"
                self.notice("未能完成截图处理", message)
            }
        }
    }

    private func present(blocks: [LocatedText], image: CGImage, selection: Selection, translate: Bool) {
        let state = ResultState(blocks: blocks, translate: translate, targetCode: preferences.targetLanguage)
        let frame = CaptureGeometry.anchoredPanel(size: CGSize(width: 410, height: 345),
                                                  target: selection.rect, visible: selection.screen.visibleFrame)
        let window = makePanel(frame: frame)
        let view = translate ? AnyView(TranslationResultView(state: state)) : AnyView(ResultView(state: state))
        window.contentView = NSHostingView(rootView: view)
        window.title = "SnapText"
        window.titleVisibility = .hidden
        window.standardWindowButton(.closeButton)?.isHidden = true
        result = window
        state.onClose = { [weak self] in self?.clearSession(restoreFocus: true) }
        state.onResize = { [weak window] compact in
            let size = compact ? CGSize(width: 350, height: 52) : CGSize(width: 410, height: 345)
            let frame = CaptureGeometry.anchoredPanel(size: size, target: selection.rect,
                                                      visible: selection.screen.visibleFrame)
            window?.setFrame(frame, display: true)
        }
        state.onTranslated = { [weak self, weak state, weak window] in
            guard let self, let state,
                  let patches = OverlayPlanner.plan(image: image, blocks: blocks,
                                                    translated: state.translations, size: selection.rect.size)
            else { return }
            let panel = NSPanel(contentRect: selection.rect, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false, screen: selection.screen)
            panel.setFrame(selection.rect, display: false)
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            panel.ignoresMouseEvents = true
            panel.hasShadow = false
            panel.isReleasedWhenClosed = false
            let view = OverlayView(frame: CGRect(origin: .zero, size: selection.rect.size),
                                   image: image, patches: patches)
            panel.contentView = view
            self.overlay = panel
            state.canOverlay = true
            state.isOverlay = self.preferences.prefersOverlay
            view.showPatches = state.isOverlay
            if state.isOverlay {
                panel.orderFrontRegardless()
                self.result?.orderFrontRegardless()
            }
            state.onToggleOverlay = { [weak panel, weak view, weak state, weak window] in
                guard let panel, let view, let state else { return }
                state.isOverlay.toggle()
                view.showPatches = state.isOverlay
                panel.orderFrontRegardless()
                window?.orderFrontRegardless()
            }
            if state.isOverlay { state.showCompact(true) }
            state.onTranslated = nil
        }
        window.makeKeyAndOrderFront(nil)
    }

    private func scheduleHUD(selection: Selection, generation token: UUID) {
        pendingHUD = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self, self.generation == token else { return }
            let frame = CaptureGeometry.anchoredPanel(size: CGSize(width: 242, height: 54),
                target: selection.rect, visible: selection.screen.visibleFrame)
            let panel = self.makePanel(frame: frame)
            panel.titleVisibility = .hidden
            panel.standardWindowButton(.closeButton)?.isHidden = true
            panel.contentView = NSHostingView(rootView: ProcessingView { [weak self] in
                self?.clearSession(restoreFocus: true)
            })
            self.progressPanel = panel
            panel.makeKeyAndOrderFront(nil)
        }
    }

    private func hideHUD() {
        pendingHUD?.cancel()
        pendingHUD = nil
        progressPanel?.orderOut(nil)
        progressPanel?.contentView = nil
        progressPanel = nil
    }

    private func makePanel(frame: CGRect) -> KeyPanel {
        let panel = KeyPanel(contentRect: frame, styleMask: [.titled, .utilityWindow, .fullSizeContentView],
                             backing: .buffered, defer: false)
        panel.setFrame(frame, display: false)
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.titlebarAppearsTransparent = true
        panel.hidesOnDeactivate = false
        panel.onCancel = { [weak self] in self?.clearSession(restoreFocus: true) }
        return panel
    }

    private func clearSession(restoreFocus: Bool) {
        generation = UUID()
        captureActive = false
        activeTask?.cancel()
        activeTask = nil
        hideHUD()
        selector.dismiss()
        for panel in [result as NSPanel?, overlay, noticePanel as NSPanel?] {
            panel?.orderOut(nil)
            panel?.contentView = nil
        }
        result = nil; overlay = nil; noticePanel = nil
        if restoreFocus, NSApp.isActive {
            restoreApp?.activate()
            restoreApp = nil
        }
    }

    private func requestPermission() {
        if !preferences.hasRequestedCapture {
            preferences.hasRequestedCapture = true
            if CGRequestScreenCaptureAccess() {
                notice("屏幕录制权限已开启", "请再次使用快捷键开始框选。")
                return
            }
        }
        notice("需要屏幕录制权限", "请在系统设置的「隐私与安全性」中允许 SnapText 录制屏幕。若系统提示，退出并重开 SnapText。截图不会上传。", openSettings: true)
    }

    private func notice(_ title: String, _ message: String, openSettings: Bool = false) {
        hideHUD()
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
                   ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let panel = makePanel(frame: CGRect(x: area.midX-195, y: area.midY-86, width: 390, height: 172))
        panel.titleVisibility = .hidden
        panel.contentView = NSHostingView(rootView: NoticeView(title: title, message: message,
                                                               canOpenSettings: openSettings,
            settings: {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                    NSWorkspace.shared.open(url)
                }
            }, dismiss: { [weak self] in self?.clearSession(restoreFocus: true) }))
        noticePanel = panel
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    @objc private func showSettings() {
        clearSession(restoreFocus: false)
        let panel = settingsPanel ?? makePanel(frame: CGRect(x: 0,y: 0,width: 490,height: 455))
        panel.title = "SnapText 设置"
        panel.titlebarAppearsTransparent = false
        panel.titleVisibility = .visible
        panel.standardWindowButton(.closeButton)?.isHidden = true
        panel.level = .normal
        panel.onCancel = { [weak self] in self?.closeSettings() }
        panel.contentView = NSHostingView(rootView: SettingsView(preferences: preferences,
            record: { [weak self] in self?.record($0) },
            reset: { [weak self] in self?.resetShortcuts() },
            dismiss: { [weak self] in self?.closeSettings() }))
        if settingsPanel == nil { panel.center() }
        settingsPanel = panel
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    private func closeSettings() {
        stopRecording()
        settingsPanel?.orderOut(nil)
    }

    private func record(_ action: Action) {
        stopRecording()
        recorder = action
        preferences.message = "请按下新的组合键，Esc 取消。"
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.settingsPanel?.isKeyWindow == true, let action = self.recorder else {
                return event
            }
            if event.keyCode == 53 {
                self.stopRecording()
                self.preferences.message = "未更改快捷键。"
                return nil
            }
            guard let shortcut = Shortcut.from(event) else {
                self.preferences.message = "快捷键需包含 ⌃、⌥ 或 ⌘。也可按 Esc 取消。"
                return nil
            }
            self.stopRecording()
            if Action.allCases.contains(where: {
                $0 != action && self.preferences.shortcut($0).sameKeys(as: shortcut)
            }) {
                self.preferences.message = "这个快捷键已用于 SnapText 的另一项操作。"
                return nil
            }
            let previous = self.preferences.failed.contains(action) ? nil : self.preferences.shortcut(action)
            if self.hotKeys?.register(action, as: shortcut, replacing: previous) == true {
                self.preferences.set(shortcut, for: action)
                self.preferences.failed.remove(action)
                self.preferences.message = "已更新「" + action.title + "」快捷键。"
                self.refreshMenu()
            } else {
                self.preferences.message = "系统未能注册这个快捷键，可能已被占用。"
            }
            return nil
        }
    }

    private func stopRecording() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
        recorder = nil
    }

    private func resetShortcuts() {
        stopRecording()
        hotKeys?.stop()
        hotKeys = HotKeys { [weak self] in self?.start($0) }
        var failures: Set<Action> = []
        for action in Action.allCases {
            preferences.set(action.defaultShortcut, for: action)
            if hotKeys?.register(action, as: action.defaultShortcut) != true { failures.insert(action) }
        }
        preferences.failed = failures
        preferences.message = failures.isEmpty ? "已恢复默认快捷键。" : "已恢复默认设置，部分组合键被占用。"
        refreshMenu()
    }
}
