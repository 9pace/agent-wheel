import AppKit
import Carbon.HIToolbox

/// Watches the extra mouse buttons and keeps the ones that open the wheel from the app under
/// the pointer. Left clicks, right clicks, scrolling and keys never come this way.
final class MouseButtonTap {
    /// The buttons that are ours. Any other passes through untouched.
    var buttons: Set<Int> = []
    /// One of them went down.
    var onPress: ((Int) -> Void)?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { tap != nil }

    /// Needs Accessibility. False when macOS won't allow the tap.
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let mask: CGEventMask = (1 << CGEventType.otherMouseDown.rawValue) | (1 << CGEventType.otherMouseUp.rawValue)
            | (1 << CGEventType.otherMouseDragged.rawValue)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, ctx in
                Unmanaged<MouseButtonTap>.fromOpaque(ctx!).takeUnretainedValue().handle(type, event)
            }, userInfo: ctx)
        else { return false }
        tap = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        Log.write("mouse button tap started")
        return true
    }

    func stop() {
        guard let port = tap else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        CFMachPortInvalidate(port)
        tap = nil
        source = nil
        Log.write("mouse button tap stopped")
    }

    /// What to do with one event of a button: keep it from the app in front, and whether it is a press.
    static func verdict(down: Bool, button: Int, ours: Set<Int>) -> (keep: Bool, press: Bool) {
        guard ours.contains(button) else { return (false, false) }
        return (true, down)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // macOS switches a tap off when it is slow to answer; switch it back on.
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        let button = Int(event.getIntegerValueField(.mouseEventButtonNumber))
        let verdict = Self.verdict(down: type == .otherMouseDown, button: button, ours: buttons)
        if verdict.press { onPress?(button) }
        return verdict.keep ? nil : Unmanaged.passUnretained(event)
    }
}

/// Keyboard shortcuts that work in every app. macOS hands over only the shortcuts registered
/// here and no other key, so this needs no permission.
final class HotKeys {
    private var handlers: [UInt32: () -> Void] = [:]
    private var refs: [UInt32: EventHotKeyRef] = [:]
    private var nextID: UInt32 = 1
    private var installed = false
    private static let signature: OSType = 0x4157_484C      // "AWHL"

    /// Returns a number to unregister it by, or nil when macOS refuses the shortcut.
    func register(code: UInt32, modifiers: UInt32, _ handler: @escaping () -> Void) -> UInt32? {
        install()
        let id = nextID
        nextID += 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(code, modifiers, EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else {
            Log.write("hot key \(code) with modifiers \(modifiers) was refused (\(status))")
            return nil
        }
        refs[id] = ref
        handlers[id] = handler
        return id
    }

    func unregister(_ id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        handlers[id] = nil
    }

    private func install() {
        guard !installed else { return }
        installed = true
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, ctx in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            Unmanaged<HotKeys>.fromOpaque(ctx!).takeUnretainedValue().handlers[id.id]?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), nil)
    }
}
