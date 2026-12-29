import AppKit
import Carbon.HIToolbox

/// Keys that work while another app is in front. This needs no special permission.
/// Control + Option + S always works. The arrows and Escape work only while the board is open.
enum Shortcut {
    static let label = "Control + Option + S", main: UInt32 = 1
    static let whileOpen = [kVK_UpArrow, kVK_DownArrow, kVK_LeftArrow, kVK_RightArrow, kVK_Escape]
    private static var actions: [UInt32: () -> Void] = [:], keys: [UInt32: EventHotKeyRef] = [:], listening = false

    @discardableResult
    static func on(_ id: UInt32, key: Int, modifiers: Int = 0, _ action: @escaping () -> Void) -> Bool {
        if !listening {
            listening = true
            var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var id = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
                DispatchQueue.main.async { Shortcut.actions[id.id]?() }
                return noErr
            }, 1, &kind, nil, nil)
        }
        off(id)
        var ref: EventHotKeyRef?
        guard RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x5342_4F44, id: id), GetApplicationEventTarget(), 0, &ref) == noErr else { return false }
        keys[id] = ref; actions[id] = action
        return true
    }
    static func off(_ id: UInt32) {
        if let k = keys.removeValue(forKey: id) { UnregisterEventHotKey(k) }
        actions[id] = nil
    }

    /// The arrows and Escape, for a board that was opened with the pointer.
    static func openKeys(_ action: ((Int) -> Void)?) {
        for k in whileOpen { if let action { on(100 + UInt32(k), key: k) { action(k) } } else { off(100 + UInt32(k)) } }
    }
    static var hasOpenKeys: Bool { keys[100 + UInt32(kVK_DownArrow)] != nil }
}

/// Takes the whole keyboard once the board was opened with the shortcut or an
/// arrow key was pressed on it. It is an invisible window of its own, so closing
/// it hands the keyboard straight back to the app in front, which stays active
/// the whole time.
final class KeyCatcher: NSPanel {
    var onKey: (Int) -> Bool = { _ in false }
    var onLeave: () -> Void = {}

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 1, height: 1), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false; backgroundColor = .clear; hasShadow = false; ignoresMouseEvents = true
        hidesOnDeactivate = false; isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ e: NSEvent) {
        if e.type == .keyDown { if !onKey(Int(e.keyCode)) { NSSound.beep() } } else { super.sendEvent(e) }
    }
    override func resignKey() { super.resignKey(); if isVisible { onLeave() } }

    func take(near f: NSRect) { setFrameOrigin(NSPoint(x: f.midX, y: f.midY)); makeKeyAndOrderFront(nil) }
    func release() { orderOut(nil) }
}
