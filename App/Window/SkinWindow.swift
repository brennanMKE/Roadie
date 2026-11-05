import AppKit
import OSLog
import SkinKit

/// #0275: key presses in the skinned windows and where they went, at `.debug` (not persisted unless turned on).
private let keyLog = Logger(subsystem: "co.sstools.roadie", category: "Keys")

/// Borderless, non-opaque window for a skinned view. Key and main like a titled window.
final class SkinWindow: NSWindow {
    init(contentSize: CGSize) {
        super.init(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.borderless, .miniaturizable], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = false
        isReleasedWhenClosed = false
        tabbingMode = .disallowed
        animationBehavior = .documentWindow
    }

    /// Called after a left mouse-down anywhere in the window has been handled.
    var onLeftMouseDown: (() -> Void)?

    /// A click anywhere in the window (Webamp's `FocusTarget`), after AppKit has handled it, so a window that is already
    /// key can still pull its group forward.
    /// A secondary click (right-click, or Control-click); returning true swallows the event.
    var onRightMouseDown: ((NSEvent) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            let responder = firstResponder.map { String(describing: type(of: $0)) } ?? "nil"
            keyLog.debug("keyDown \(event.keyCode, privacy: .public) \"\(event.charactersIgnoringModifiers ?? "", privacy: .public)\" flags \(event.modifierFlags.intersection(.deviceIndependentFlagsMask).rawValue, privacy: .public) repeat \(event.isARepeat, privacy: .public) window \(self.identifier?.rawValue ?? self.title, privacy: .public) firstResponder \(responder, privacy: .public) fullKeyboardAccess \(NSApp.isFullKeyboardAccessEnabled, privacy: .public)")
        }
        let isSecondary = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        if isSecondary, let onRightMouseDown, onRightMouseDown(event) { return }
        super.sendEvent(event)
        if event.type == .leftMouseDown { onLeftMouseDown?() }
    }

    /// A window row's key (by default the bare Winamp keys) pressed while this window is key.
    var onHotkey: ((WinampHotkey) -> Void)?

    /// The current bindings, read on each key press.
    var shortcutMap: () -> ShortcutMap = { .defaults }

    /// Reached only at the end of a skinned window's responder chain, so text fields in other windows never lose keys.
    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if let hotkey = shortcutMap().hotkey(
            charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
            command: flags.contains(.command), control: flags.contains(.control),
            option: flags.contains(.option), shift: flags.contains(.shift), isRepeat: event.isARepeat),
            let onHotkey {
            keyLog.debug("hotkey \(String(describing: hotkey), privacy: .public)")
            onHotkey(hotkey)
            return
        }
        super.keyDown(with: event)
    }

    /// AppKit answers `false` for borderless windows, which would leave menus without a key window.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    /// Borderless windows beep here by default. Close only hides: `isReleasedWhenClosed` is false, so
    /// `makeKeyAndOrderFront` brings the same window back.
    override func performClose(_ sender: Any?) {
        if delegate?.windowShouldClose?(self) ?? true { close() }
    }

    /// Window > Minimize (⌘M) beeps on a window without a minimize button; minimize directly.
    override func performMiniaturize(_ sender: Any?) {
        miniaturize(sender)
    }
}
