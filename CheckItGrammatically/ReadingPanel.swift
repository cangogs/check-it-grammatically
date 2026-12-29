import SwiftUI

/// Store only the size chosen by the user. Each result can borrow more height.
struct PanelSizing {
    enum Kind: String {
        case menu, review
        var initial: CGSize {
            self == .menu ? CGSize(width: 432, height: 316) : CGSize(width: 460, height: 262)
        }
        var minimum: CGSize { CGSize(width: 410, height: self == .menu ? 304 : 230) }
    }

    let kind: Kind
    let defaults: UserDefaults
    private var key: String { "readingSize.\(kind.rawValue)" }

    init(_ kind: Kind, defaults: UserDefaults = .standard) {
        self.kind = kind
        self.defaults = defaults
    }

    func remember(_ size: CGSize) {
        defaults.set([Double(size.width), Double(size.height)], forKey: key)
    }

    func baseline(in area: CGRect) -> CGSize {
        let saved = defaults.array(forKey: key) as? [Double]
        var size = kind.initial
        if let saved, saved.count == 2, saved.allSatisfy({ $0.isFinite && $0 > 0 }) {
            size = CGSize(width: saved[0], height: saved[1])
        }
        return CGSize(width: min(area.width, max(kind.minimum.width, size.width)),
                      height: min(area.height, max(kind.minimum.height, size.height)))
    }

    func height(fitting desired: CGFloat, in area: CGRect) -> CGFloat {
        max(baseline(in: area).height, min(ceil(desired), floor(area.height * 0.75)))
    }

    static func constrain(_ frame: CGRect, to area: CGRect) -> CGRect {
        let width = min(frame.width, area.width)
        let height = min(frame.height, area.height)
        return CGRect(x: min(max(area.minX, frame.minX), area.maxX - width),
                      y: min(max(area.minY, frame.minY), area.maxY - height),
                      width: width, height: height)
    }
}

/// AppKit provides the native drag regions and resize cursors on every edge and corner.
@MainActor
final class ReadingPanel: NSPanel, NSWindowDelegate {
    let sizing: PanelSizing
    var onDismiss: (() -> Void)?
    weak var menuSession: MenuSession?
    private var area: CGRect
    private var dragging = false
    private var presented = false
    override var canBecomeKey: Bool { true }

    init(sizing: PanelSizing, screen: NSScreen, anchor: CGPoint? = nil) {
        self.sizing = sizing
        let visible = screen.visibleFrame
        area = visible
        let size = sizing.baseline(in: visible)
        let top = anchor?.y ?? visible.midY + size.height / 2
        let initial = CGRect(x: (anchor?.x ?? visible.midX) - size.width / 2,
                             y: top - size.height, width: size.width, height: size.height)
        var mask: NSWindow.StyleMask = [.borderless, .resizable]
        if sizing.kind == .review { mask.insert(.nonactivatingPanel) }
        super.init(contentRect: .zero, styleMask: mask, backing: .buffered, defer: false)
        title = AppHeading.name
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = sizing.kind == .review
        isReleasedWhenClosed = false
        isRestorable = false
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        updateLimits(visible)
        setFrame(PanelSizing.constrain(initial, to: visible), display: false)
        delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(displaysChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func install<Content: View>(_ view: Content) {
        let outline = RoundedRectangle(cornerRadius: 16, style: .continuous)
        let host = NSHostingView(rootView: view
            .background(Color(nsColor: .windowBackgroundColor), in: outline)
            .clipShape(outline)
            .overlay(outline.strokeBorder(.quaternary).allowsHitTesting(false)))
        // Leave the edges to AppKit for live resizing.
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        // A root NSHostingView resets the window limits during layout.
        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        host.frame = container.bounds
        container.addSubview(host)
        contentView = container
    }

    func present() {
        presented = true
        makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        guard presented else { return }
        presented = false
        delegate = nil
        orderOut(nil)
        contentView = nil
        onDismiss?()
        onDismiss = nil
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // A click in the selectable preview can move focus away from the input.
        if let session = menuSession, let editor = session.editor as? MenuTextView,
           !editor.hasMarkedText() {
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if modifiers == .command && event.charactersIgnoringModifiers == "v" {
                session.focus()
                editor.paste(nil)
                return true
            }
            if modifiers.isEmpty && (event.keyCode == 36 || event.keyCode == 76) && !session.result.isEmpty {
                session.copy(to: editor.pasteboard())
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { dismiss() }

    func windowDidResignKey(_ notification: Notification) { dismiss() }

    private func updateLimits(_ visible: CGRect) {
        area = visible
        minSize = CGSize(width: min(visible.width, sizing.kind.minimum.width),
                         height: min(visible.height, sizing.kind.minimum.height))
        maxSize = visible.size
    }

    @objc private func displaysChanged() {
        guard let target = screen ?? NSScreen.main else { return }
        updateLimits(target.visibleFrame)
        let bounded = PanelSizing.constrain(frame, to: area)
        if frame != bounded { setFrame(bounded, display: true) }
    }

    func windowDidChangeScreen(_ notification: Notification) {
        if !dragging, isVisible { displaysChanged() }
    }

    func windowWillStartLiveResize(_ notification: Notification) { dragging = true }

    func windowDidEndLiveResize(_ notification: Notification) {
        dragging = false
        displaysChanged()
        sizing.remember(frame.size)
    }

    func fit(height: CGFloat) {
        guard !dragging, !inLiveResize else { return }
        let target = sizing.height(fitting: height, in: area)
        guard abs(frame.height - target) >= 1 else { return }
        let next = CGRect(x: frame.minX, y: frame.maxY - target, width: frame.width, height: target)
        setFrame(PanelSizing.constrain(next, to: area), display: true)
    }
}
