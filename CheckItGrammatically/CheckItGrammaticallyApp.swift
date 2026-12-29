import SwiftUI
import KeyboardShortcuts

@main
@MainActor
final class CheckItGrammaticallyApp: NSObject, NSApplicationDelegate {
    private let settings = SettingsStore()
    private lazy var review = FloatingPanelController(settings: settings)
    private lazy var session = MenuSession { [settings] text, mode in
        guard settings.configured else { throw APIError.missingKey }
        return try await settings.check(text, mode: mode)
    }
    private var menuPanel: ReadingPanel?
    private var item: NSStatusItem!

    static func main() {
        let app = NSApplication.shared
        let delegate = CheckItGrammaticallyApp()
        app.setActivationPolicy(.accessory)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMenu()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(systemSymbolName: "checkmark.square.fill", accessibilityDescription: AppHeading.name)
            button.image = image?.withSymbolConfiguration(.init(pointSize: 17, weight: .semibold))
            button.image?.isTemplate = true
            button.toolTip = AppHeading.name
            button.setAccessibilityLabel(AppHeading.name)
            button.target = self
            button.action = #selector(toggle)
        }

        KeyboardShortcuts.onKeyUp(for: .checkSelection) { [weak self] in
            guard let self else { return }
            if settings.configured { review.show() } else { showSettings() }
        }
    }

    private func installMenu() {
        let bar = NSMenu()
        let appMenu = NSMenu(title: AppHeading.name)
        let appItem = bar.addItem(withTitle: AppHeading.name, action: nil, keyEquivalent: "")
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "Settings…", action: #selector(showSettings), keyEquivalent: ",").target = self
        appMenu.addItem(withTitle: "Quit \(AppHeading.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let edit = NSMenu(title: "Edit")
        bar.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = edit
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        NSApp.mainMenu = bar
    }

    @objc private func toggle() {
        if let menuPanel { menuPanel.dismiss(); return }
        guard let button = item.button, let bar = button.window,
              let screen = bar.screen ?? NSScreen.main else { return }
        let rect = bar.convertToScreen(button.convert(button.bounds, to: nil))
        let anchor = CGPoint(x: rect.midX, y: min(rect.minY, screen.visibleFrame.maxY) - 4)
        let panel = ReadingPanel(sizing: PanelSizing(.menu), screen: screen, anchor: anchor)
        let view = PopoverView(session: session, openSettings: { [weak self] in self?.showSettings() })
            .environmentObject(settings)
        panel.menuSession = session
        panel.install(view)
        panel.onDismiss = { [weak self] in
            self?.session.didClose()
            self?.menuPanel = nil
        }
        menuPanel = panel
        NSApp.activate()
        panel.present()
        session.focus(selectDraft: true)
    }

    @objc private func showSettings() {
        menuPanel?.dismiss()
        settings.show()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { toggle() }
        return true
    }
}
