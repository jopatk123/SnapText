import AppKit
import Carbon.HIToolbox

enum Action: UInt32, CaseIterable {
    case ocr = 1, translate = 2, screenshot = 3
    var title: String {
        switch self {
        case .ocr: "截图取字"
        case .translate: "截图翻译"
        case .screenshot: "截图复制图片"
        }
    }
    var defaultShortcut: Shortcut {
        let key: UInt32 = switch self {
        case .ocr: UInt32(kVK_ANSI_1)
        case .translate: UInt32(kVK_ANSI_2)
        case .screenshot: UInt32(kVK_ANSI_3)
        }
        return Shortcut(code: key, modifiers: UInt32(optionKey | controlKey),
                        label: "⌃⌥" + String(rawValue))
    }
}

struct Shortcut: Equatable, Codable {
    let code: UInt32
    let modifiers: UInt32
    let label: String

    static func from(_ event: NSEvent) -> Self? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.intersection([.control, .option, .command]).isEmpty,
              ![UInt16(kVK_Escape), 54, 55, 56, 57, 58, 59, 60, 61, 62, 63].contains(event.keyCode),
              let key = event.charactersIgnoringModifiers, !key.isEmpty
        else { return nil }
        var modifiers: UInt32 = 0
        var label = ""
        for (flag, carbon, name) in [(NSEvent.ModifierFlags.control, controlKey, "⌃"),
                                      (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"),
                                      (.command, cmdKey, "⌘")] where flags.contains(flag) {
            modifiers |= UInt32(carbon)
            label += name
        }
        let symbols: [UInt16: String] = [36:"↩", 48:"⇥", 49:"空格", 51:"⌫", 123:"←", 124:"→", 125:"↓", 126:"↑"]
        if let symbol = symbols[event.keyCode] { label += symbol }
        else if key.unicodeScalars.allSatisfy({ $0.value >= 32 && $0.value < 0xF700 }) {
            label += key.uppercased()
        } else { label += "#" + String(event.keyCode) }
        return Self(code: UInt32(event.keyCode), modifiers: modifiers, label: label)
    }

    func sameKeys(as other: Shortcut) -> Bool { code == other.code && modifiers == other.modifiers }
}

@MainActor
final class HotKeys {
    private var events: EventHandlerRef?
    private var refs: [Action: EventHotKeyRef] = [:]
    private let onAction: (Action) -> Void
    private static let signature: OSType = 0x53747874

    init(onAction: @escaping (Action) -> Void) {
        self.onAction = onAction
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID(signature: 0, id: 0)
            let status = GetEventParameter(event, OSType(kEventParamDirectObject),
                                           OSType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr, identifier.signature == 0x53747874,
                  let action = Action(rawValue: identifier.id)
            else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            DispatchQueue.main.async { owner.onAction(action) }
            return noErr
        }, 1, &spec, context, &events)
    }

    func register(_ action: Action, as shortcut: Shortcut, replacing previous: Shortcut? = nil) -> Bool {
        guard events != nil else { return false }
        if let ref = refs.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
        let id = EventHotKeyID(signature: Self.signature, id: action.rawValue)
        var next: EventHotKeyRef?
        let result = RegisterEventHotKey(shortcut.code, shortcut.modifiers, id,
                                         GetApplicationEventTarget(), 0, &next)
        if result == noErr, let next { refs[action] = next; return true }
        if let previous { _ = register(action, as: previous) }
        return false
    }

    func stop() {
        refs.values.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        if let events { RemoveEventHandler(events); self.events = nil }
    }
}
