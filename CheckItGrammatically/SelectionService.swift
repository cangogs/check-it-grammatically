import AppKit
import ApplicationServices
import Carbon.HIToolbox

struct Selection {
    let app: NSRunningApplication
    let window: AXUIElement
    let element: AXUIElement
    let range: CFRange
    let text: String

    func matches(_ other: Selection) -> Bool {
        app == other.app && CFEqual(window, other.window)
            && CFEqual(element, other.element) && range.location == other.range.location
            && range.length == other.range.length && text.utf8.elementsEqual(other.text.utf8)
    }
}

enum SelectionFailure: LocalizedError {
    case permission, secure, unavailable, changed, clipboard, unconfirmed
    var errorDescription: String? {
        switch self {
        case .permission: "To check selected text, allow Check it Grammatically in Privacy & Security → Accessibility. The menu bar works without this permission."
        case .secure: "Check it Grammatically skips secure fields."
        case .unavailable: "Select text in a supported editor, or paste it into Check it Grammatically from the menu bar."
        case .changed: "The app or selection changed. Select the text again or use Copy."
        case .clipboard: "Couldn’t safely use the clipboard. Use Copy to paste manually."
        case .unconfirmed: "Couldn’t confirm the paste. Check the original before trying again."
        }
    }
}

@MainActor
enum SelectionService {
    private static func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    private static func element(_ name: String, of parent: AXUIElement) -> AXUIElement? {
        guard let value = attribute(name, of: parent), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func focused() throws -> (NSRunningApplication, AXUIElement, AXUIElement) {
        guard AccessibilityPermission.isGranted else { throw SelectionFailure.permission }
        guard !IsSecureEventInputEnabled() else { throw SelectionFailure.secure }
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else { throw SelectionFailure.unavailable }
        let owner = AXUIElementCreateApplication(app.processIdentifier)
        guard let window = element(kAXFocusedWindowAttribute, of: owner),
              let field = element(kAXFocusedUIElementAttribute, of: owner),
              attribute(kAXRoleAttribute, of: field) != nil else { throw SelectionFailure.unavailable }
        var pid: pid_t = 0
        guard AXUIElementGetPid(field, &pid) == .success, pid == app.processIdentifier,
              attribute(kAXSubroleAttribute, of: field) as? String != kAXSecureTextFieldSubrole,
              attribute("AXProtectedContent", of: field) as? Bool != true else { throw SelectionFailure.secure }
        return (app, window, field)
    }

    static func capture() throws -> Selection {
        let (app, window, field) = try focused()
        var range = CFRange()
        guard let value = attribute(kAXSelectedTextRangeAttribute, of: field),
              CFGetTypeID(value) == AXValueGetTypeID(),
              AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0, range.length > 0,
              let text = attribute(kAXSelectedTextAttribute, of: field) as? String,
              text.utf16.count == range.length, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              app.isActive else { throw SelectionFailure.unavailable }
        return Selection(app: app, window: window, element: field, range: range, text: text)
    }

    private static var pasting = false

    static func replace(_ original: Selection, with text: String) async throws {
        func validate() throws {
            guard !original.app.isTerminated, let current = try? capture(), original.matches(current) else { throw SelectionFailure.changed }
        }
        try validate()
        guard !pasting,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        else { throw SelectionFailure.clipboard }
        pasting = true
        defer { pasting = false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        let clipboard = try ClipboardBackup(.general)
        try validate()
        try clipboard.write(text)
        defer { clipboard.restore() }
        try validate()
        guard clipboard.ownsContents, original.app.isActive else { throw SelectionFailure.changed }
        // Target the captured process only. The editor handles paste and owns its Undo history.
        down.postToPid(original.app.processIdentifier)
        up.postToPid(original.app.processIdentifier)
        for _ in 0..<16 {
            try? await Task.sleep(for: .milliseconds(50))
            guard let (app, window, field) = try? focused(), app == original.app,
                  CFEqual(window, original.window), CFEqual(field, original.element) else { break }
            if let selected = attribute(kAXSelectedTextAttribute, of: field) as? String, selected.isEmpty {
                return
            }
        }
        throw SelectionFailure.unconfirmed
    }
}

@MainActor
final class ClipboardBackup {
    private let board: NSPasteboard
    private let items: [NSPasteboardItem]
    private var generation: Int
    var ownsContents: Bool { board.changeCount == generation }

    init(_ board: NSPasteboard) throws {
        self.board = board
        generation = board.changeCount
        guard let originals = board.pasteboardItems else { throw SelectionFailure.clipboard }
        items = try originals.map { original in
            let item = NSPasteboardItem()
            for type in original.types {
                // AppKit may advertise an unavailable synthesized UTF-16 flavor.
                if type.rawValue == "public.utf16-external-plain-text",
                   original.data(forType: type) == nil, original.data(forType: .string) != nil { continue }
                guard let data = original.data(forType: type), item.setData(data, forType: type)
                else { throw SelectionFailure.clipboard }
            }
            return item
        }
    }

    func write(_ text: String) throws {
        guard ownsContents else { throw SelectionFailure.clipboard }
        generation = board.clearContents()
        let item = NSPasteboardItem()
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        guard item.setString(text, forType: .string), board.writeObjects([item]) else {
            restore()
            throw SelectionFailure.clipboard
        }
        generation = board.changeCount
    }

    func restore() {
        guard ownsContents else { return }
        board.clearContents()
        if !items.isEmpty { board.writeObjects(items) }
    }
}
