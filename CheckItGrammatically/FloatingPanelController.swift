import SwiftUI

@MainActor
final class FloatingPanelController {
    private var panel: ReadingPanel?
    private let settings: SettingsStore

    init(settings: SettingsStore) { self.settings = settings }

    func show() {
        close()
        let selection: Selection?
        let failure: SelectionFailure?
        do {
            selection = try SelectionService.capture()
            failure = nil
        } catch {
            selection = nil
            failure = error as? SelectionFailure ?? .unavailable
        }
        let view = FloatingPanelView(selection: selection, failure: failure) { [weak self] in
            self?.close()
        }.environmentObject(settings)
        // Stay nonactivating so the source editor keeps its selection.
        guard let screen = NSScreen.main else { return }
        let panel = ReadingPanel(sizing: PanelSizing(.review), screen: screen)
        panel.install(view)
        panel.onDismiss = { [weak self] in self?.panel = nil }
        self.panel = panel
        panel.present()
    }

    func close() { panel?.dismiss() }
}
