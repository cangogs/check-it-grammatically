import AppKit
import Combine

/// Lives as long as the status item, even when the panel is closed.
@MainActor
final class MenuSession: ObservableObject {
    typealias Check = @MainActor (String, ToneContext) async throws -> String
    private let check: Check
    private var request: Task<Void, Never>?
    weak var editor: NSTextView?
    @Published private(set) var input = ""
    @Published private(set) var resultID = 0
    @Published private(set) var original = ""
    @Published private(set) var result = ""
    @Published private(set) var error = ""
    @Published private(set) var busy = false
    @Published private(set) var copied = false
    @Published private(set) var mode = ToneContext.grammar

    init(check: @escaping Check) { self.check = check }

    var hasText: Bool { !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    func focus(selectDraft: Bool = false) {
        guard let editor, let window = editor.window else { return }
        window.makeFirstResponder(editor)
        if selectDraft && !editor.string.isEmpty { editor.selectAll(nil) }
    }

    func typed(_ text: String) {
        request?.cancel()
        request = nil
        input = text
        original = ""
        result = ""
        error = ""
        busy = false
        copied = false
    }

    func pasted(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        typed(text)
        submit()
    }

    func choose(_ newMode: ToneContext) {
        guard mode != newMode else { return }
        mode = newMode
        if !result.isEmpty || busy { submit() }
    }

    func submit() {
        guard hasText || !original.isEmpty else { return }
        let source = hasText ? input : original
        request?.cancel()
        // A new mode invalidates the old preview. Keep the draft available for retry.
        input = source
        original = ""
        result = ""
        error = ""
        copied = false
        busy = true
        request = Task { [weak self, check, mode] in
            do {
                let response = try await check(source, mode)
                guard !Task.isCancelled else { return }
                self?.original = source
                self?.input = ""
                self?.editor?.undoManager?.removeAllActions()
                self?.resultID += 1
                self?.result = response
            } catch {
                guard !Task.isCancelled else { return }
                self?.error = APIError.message(error)
            }
            self?.busy = false
        }
    }

    func copy(to board: NSPasteboard = .general) {
        guard !result.isEmpty, !busy else { return }
        board.clearContents()
        copied = board.setString(result, forType: .string)
        if !copied { error = "Couldn’t copy. Try again." }
    }

    func clear(refocus: Bool = true) {
        typed("")
        mode = .grammar
        editor?.undoManager?.removeAllActions()
        if refocus { focus() }
    }

    func didClose() {
        if copied || (!busy && result.isEmpty && error.isEmpty && !hasText) {
            clear(refocus: false)
        }
    }

    #if DEBUG
    func waitForCheck() async { await request?.value }
    #endif
}
