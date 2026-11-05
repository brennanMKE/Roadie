import AppKit
import Carbon.HIToolbox
import SkinKit
import SwiftUI

/// A field that records a key (#0279, design docs/design/shortcuts.md §8). It's a button: focus doesn't record, so a
/// keyboard user can Tab past it. A click, Space, Return or AXPress starts recording; then the next key commits, Esc
/// cancels, Tab cancels and moves on, and a click anywhere else cancels.
final class ShortcutRecorderView: NSView {
    static let prompt = "Press a shortcut…"

    var title = ""
    var displayString = "" {
        didSet { if displayString != oldValue { needsDisplay = true } }
    }
    /// Announced when `onCommit` refuses a key.
    var refusalText = ""
    var onRecordingStarted: (() -> Void)?
    /// Asked for each key while recording; false refuses it and recording goes on.
    var onCommit: ((ShortcutBinding) -> Bool)?

    private(set) var isRecording = false {
        didSet {
            needsDisplay = true
            NSAccessibility.post(element: self, notification: .valueChanged)
            watchClicks(isRecording)
        }
    }
    private var clickMonitor: Any?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        focusRingType = .exterior
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not used")
    }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { cancelRecording() }
        return resigned
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { cancelRecording() }
        super.viewWillMove(toWindow: newWindow)
    }

    override func mouseDown(with event: NSEvent) {
        // SwiftUI doesn't make a wrapped NSView first responder on a click.
        startRecording()
    }

    /// AppKit offers modified keys here before `keyDown`, and then to the menu bar, so a key being recorded is swallowed
    /// or its menu item would fire. Otherwise `super`: menu items work with the recorder merely focused.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard isRecording, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        record(event)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if isRecording {
            record(event)
        } else if Self.startsRecording(event) {
            startRecording()
        } else {
            super.keyDown(with: event)
        }
    }

    private static func startsRecording(_ event: NSEvent) -> Bool {
        let keyCode = Int(event.keyCode)
        return !event.isARepeat && event.modifierFlags.isDisjoint(with: [.command, .control, .option, .shift])
            && (keyCode == kVK_Space || keyCode == kVK_Return || keyCode == kVK_ANSI_KeypadEnter)
    }

    @discardableResult
    private func startRecording() -> Bool {
        guard window?.makeFirstResponder(self) == true else { return false }
        if !isRecording {
            isRecording = true
            onRecordingStarted?()
        }
        return true
    }

    private func cancelRecording() {
        if isRecording { isRecording = false }
    }

    /// While recording, a click anywhere else in the app ends it: most controls, Reset among them, don't take first
    /// responder, so the next key would rebind this row. Only clicks, and only while recording; keys still reach the
    /// recorder through the responder chain.
    private func watchClicks(_ watching: Bool) {
        if let clickMonitor {
            NSEvent.removeMonitor(clickMonitor)
            self.clickMonitor = nil
        }
        guard watching else { return }
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
            if let self, event.window !== self.window || !self.bounds.contains(self.convert(event.locationInWindow, from: nil)) {
                self.cancelRecording()
            }
            return event
        }
    }

    private func record(_ event: NSEvent) {
        // The Space or Return that started recording may still be held.
        if event.isARepeat { return }
        switch Int(event.keyCode) {
        case kVK_Escape:
            cancelRecording()
        case kVK_Tab:
            cancelRecording()
            if event.modifierFlags.contains(.shift) {
                window?.selectPreviousKeyView(nil)
            } else {
                window?.selectNextKeyView(nil)
            }
        default:
            let flags = event.modifierFlags
            guard let binding = ShortcutBinding(
                charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
                command: flags.contains(.command), control: flags.contains(.control),
                option: flags.contains(.option), shift: flags.contains(.shift))
            else { return refuse("This key can't be used.") }
            guard onCommit?(binding) == true else { return refuse(refusalText) }
            displayString = binding.displayString
            isRecording = false
            announce("\(title) set to \(binding.displayString)")
        }
    }

    private func refuse(_ text: String) {
        NSSound.beep()
        announce(text)
    }

    private func announce(_ text: String) {
        NSAccessibility.post(
            element: NSApplication.shared, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .button }
    override func accessibilityLabel() -> String? { "\(title) shortcut" }
    override func accessibilityValue() -> Any? { shownText }
    override func accessibilityPerformPress() -> Bool { startRecording() }

    // MARK: Drawing

    private var shownText: String { isRecording ? Self.prompt : displayString }

    private var outline: NSBezierPath {
        NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
    }

    override var focusRingMaskBounds: NSRect { bounds }

    override func drawFocusRingMask() {
        outline.fill()
    }

    override func draw(_ dirtyRect: NSRect) {
        let path = outline
        if isRecording {
            NSColor.controlAccentColor.withAlphaComponent(0.12).setFill()
            NSColor.controlAccentColor.setStroke()
            path.lineWidth = 1.5
        } else {
            NSColor.controlBackgroundColor.setFill()
            NSColor.separatorColor.setStroke()
            path.lineWidth = 1
        }
        path.fill()
        path.stroke()

        let text = NSAttributedString(string: shownText, attributes: [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: isRecording ? NSColor.secondaryLabelColor : NSColor.labelColor,
        ])
        let size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }
}

struct ShortcutRecorder: NSViewRepresentable {
    let title: String
    let displayString: String
    let identifier: String
    let refusalText: String
    let onRecordingStarted: () -> Void
    let onCommit: (ShortcutBinding) -> Bool

    func makeNSView(context: Context) -> ShortcutRecorderView {
        let view = ShortcutRecorderView()
        // On the view itself: SwiftUI's modifier doesn't reliably reach a representable's view.
        view.setAccessibilityIdentifier(identifier)
        return view
    }

    func updateNSView(_ view: ShortcutRecorderView, context: Context) {
        view.title = title
        view.displayString = displayString
        view.refusalText = refusalText
        view.onRecordingStarted = onRecordingStarted
        view.onCommit = onCommit
    }
}
