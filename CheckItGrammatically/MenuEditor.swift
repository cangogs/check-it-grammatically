import SwiftUI

/// Only a deliberate paste starts a request. Typing, Undo and view updates stay local.
final class MenuTextView: NSTextView {
    weak var session: MenuSession?
    var pasteboard: () -> NSPasteboard = { .general }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        DispatchQueue.main.async { [weak self] in self?.session?.focus(selectDraft: true) }
    }

    override func didChangeText() {
        super.didChangeText()
        if session?.input != string { session?.typed(string) }
    }

    override func paste(_ sender: Any?) { pasteText(from: pasteboard()) }
    override func pasteAsPlainText(_ sender: Any?) { paste(sender) }
    override func pasteAsRichText(_ sender: Any?) { paste(sender) }

    func pasteText(from board: NSPasteboard) {
        guard let text = board.string(forType: .string),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        undoManager?.removeAllActions()
        string = text
        setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        scrollToBeginningOfDocument(nil)
        session?.pasted(text)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handle(event) { return true }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !handle(event) { super.keyDown(with: event) }
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let session, !hasMarkedText() else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command && event.charactersIgnoringModifiers == "v" {
            paste(nil)
            return true
        }
        guard event.keyCode == 36 || event.keyCode == 76 else { return false }
        if modifiers == .command {
            if session.hasText && !session.busy { session.submit() }
            return true
        }
        if modifiers.isEmpty && !session.result.isEmpty {
            session.copy(to: pasteboard())
            return true
        }
        return false
    }
}

struct MenuEditor: NSViewRepresentable {
    @ObservedObject var session: MenuSession

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        let text = MenuTextView(frame: scroll.contentView.bounds)
        text.session = session
        session.editor = text
        text.isRichText = false
        text.drawsBackground = false
        text.font = .systemFont(ofSize: 15)
        text.textColor = .labelColor
        text.insertionPointColor = .labelColor
        text.textContainerInset = .init(width: 7, height: 10)
        text.isVerticallyResizable = true
        text.isHorizontallyResizable = false
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.maxSize = .init(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        text.allowsUndo = true
        text.isAutomaticSpellingCorrectionEnabled = false
        text.isAutomaticQuoteSubstitutionEnabled = false
        text.isAutomaticDashSubstitutionEnabled = false
        text.setAccessibilityLabel("Text to check")
        scroll.documentView = text
        return scroll
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        if let editor = view.documentView as? MenuTextView, editor.string != session.input {
            editor.string = session.input
        }
    }
}
