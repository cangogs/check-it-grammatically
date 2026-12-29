import AppKit
import SwiftUI
import XCTest

final class ReadingPanelTests: XCTestCase {
    func testManualSizeSurvivesAutoFitAndRelaunch() throws {
        let suite = "window-tests.\(UUID().uuidString)"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let menu = PanelSizing(.menu, defaults: prefs)
        let area = CGRect(x: -1440, y: 40, width: 1440, height: 840)
        let chosen = CGSize(width: 620, height: 480)
        menu.remember(chosen)
        XCTAssertEqual(menu.height(fitting: 200, in: area), 480)
        XCTAssertEqual(menu.height(fitting: 550.4, in: area), 551)
        XCTAssertEqual(menu.height(fitting: 2400, in: area), 630)
        let reopened = PanelSizing(.menu, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        XCTAssertEqual(reopened.baseline(in: area), chosen)
        XCTAssertEqual(PanelSizing(.review, defaults: prefs).baseline(in: area), PanelSizing.Kind.review.initial)
        menu.remember(CGSize(width: 750, height: 800))
        XCTAssertEqual(menu.height(fitting: 3000, in: area), 800)
        let smaller = CGRect(x: 80, y: 32, width: 640, height: 580)
        XCTAssertEqual(menu.baseline(in: smaller), smaller.size)
        XCTAssertEqual(menu.baseline(in: area).height, 800)
    }

    func testScreenEdges() {
        for area in [CGRect(x: 0, y: 0, width: 900, height: 650),
                     CGRect(x: -1320, y: 24, width: 1320, height: 750)] {
            for frame in [CGRect(x: 880, y: -650, width: 480, height: 450),
                          CGRect(x: -2000, y: 780, width: 3000, height: 1600)] {
                XCTAssertTrue(area.contains(PanelSizing.constrain(frame, to: area)))
            }
        }
    }

    @MainActor func testWholeLines() {
        for available in stride(from: CGFloat(50), to: 1200, by: 0.5) {
            let clipped = ResultViewport.wholeLines(in: available)
            XCTAssertLessThanOrEqual(clipped, available)
            XCTAssertLessThan(available - clipped, ResultViewport.lineHeight)
            XCTAssertEqual(clipped.truncatingRemainder(dividingBy: ResultViewport.lineHeight), 0)
        }
    }

    #if DEBUG
    // Exercise AppKit layout without ordering a window on screen or touching the general clipboard.
    @MainActor func testHiddenMenuPanel() async throws {
        let screen = try XCTUnwrap(NSScreen.main)
        let suite = "window-tests.\(UUID().uuidString)"
        let prefs = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { prefs.removePersistentDomain(forName: suite) }
        let sizing = PanelSizing(.menu, defaults: prefs)
        let panel = ReadingPanel(sizing: sizing, screen: screen)
        defer { panel.contentView = nil; panel.close() }
        XCTAssertTrue(panel.styleMask.contains(.resizable))
        XCTAssertFalse(panel.styleMask.contains(.titled))
        XCTAssertEqual(panel.frame.size, panel.contentLayoutRect.size)
        for control in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            XCTAssertNil(panel.standardWindowButton(control))
        }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let session = MenuSession { text, _ in
            text.replacingOccurrences(of: "She go", with: "She goes")
        }
        panel.menuSession = session
        panel.install(PopoverView(session: session, openSettings: {}).environmentObject(SettingsStore()))
        let root = try XCTUnwrap(panel.contentView)
        func descendants(_ view: NSView) -> [NSView] {
            [view] + view.subviews.flatMap(descendants)
        }
        @MainActor func layout() async throws {
            for _ in 0..<4 {
                root.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(45))
            }
        }
        @MainActor func preview() throws -> NSTextView {
            let viewport = try XCTUnwrap(descendants(root).compactMap { $0 as? ResultViewport }.first)
            return try XCTUnwrap(descendants(viewport).compactMap { $0 as? NSTextView }.first)
        }
        @MainActor func key(_ code: UInt16, _ text: String, _ modifiers: NSEvent.ModifierFlags) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: panel.windowNumber, context: nil, characters: text, charactersIgnoringModifiers: text,
                isARepeat: false, keyCode: code))
        }

        let text = "She go home."
        session.pasted(text)
        await session.waitForCheck()
        try await layout()
        XCTAssertEqual(panel.minSize, sizing.kind.minimum)
        XCTAssertEqual(panel.maxSize, screen.visibleFrame.size)
        let editor = try XCTUnwrap(session.editor as? MenuTextView)
        editor.pasteboard = { board }
        let enter = try key(36, "\r", [])
        XCTAssertEqual(try preview().string, "She goes home.")
        editor.keyDown(with: enter)
        XCTAssertEqual(board.string(forType: .string), session.result)
        XCTAssertTrue(panel.performKeyEquivalent(with: try key(2, "d", .command)))
        try await layout()
        XCTAssertTrue(try preview().string.contains("go goes"))
        board.clearContents()
        panel.makeFirstResponder(try preview())
        XCTAssertTrue(panel.performKeyEquivalent(with: enter))
        XCTAssertEqual(board.string(forType: .string), "She goes home.")
        XCTAssertNil(board.data(forType: .rtf))

        let start = panel.frame.size
        session.pasted(String(repeating: "She go to the studio every day.\n\n", count: 32))
        await session.waitForCheck()
        try await layout()
        XCTAssertEqual(try preview().string, session.result)
        XCTAssertGreaterThan(panel.frame.height, start.height)
        XCTAssertLessThanOrEqual(panel.frame.height, max(start.height, screen.visibleFrame.height * 0.75))
        let reader = try preview()
        let scroll = try XCTUnwrap(reader.enclosingScrollView)
        XCTAssertGreaterThan(reader.frame.height, scroll.contentSize.height)
        XCTAssertEqual(scroll.contentSize.height.truncatingRemainder(dividingBy: ResultViewport.lineHeight), 0)
        session.pasted(text)
        await session.waitForCheck()
        try await layout()
        XCTAssertEqual(panel.frame.size, start)
        XCTAssertFalse(panel.isVisible)
    }
    #endif
}
