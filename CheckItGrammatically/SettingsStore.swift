import SwiftUI

@MainActor
final class SettingsStore: NSObject, ObservableObject, NSWindowDelegate {
    @Published private(set) var provider = Provider(rawValue: UserDefaults.standard.string(forKey: "selectedProvider") ?? "") ?? .openai
    @Published private(set) var configured = UserDefaults.standard.bool(forKey: "setupComplete")
    private var window: NSWindow?

    func model(for provider: Provider) -> String {
        UserDefaults.standard.string(forKey: "model.\(provider.id)") ?? provider.defaultModel
    }

    func hasSavedKey(_ provider: Provider) -> Bool {
        UserDefaults.standard.bool(forKey: "saved.\(provider.id)")
    }

    func save(_ provider: Provider, model: String, key: String) throws {
        guard APIClient.validModel(model, for: provider) else { throw APIError.model }
        if key.isEmpty { _ = try KeychainHelper.read(provider) }
        else { try KeychainHelper.save(key, for: provider) }
        UserDefaults.standard.set(true, forKey: "saved.\(provider.id)")
        UserDefaults.standard.set(model, forKey: "model.\(provider.id)")
        UserDefaults.standard.set(provider.id, forKey: "selectedProvider")
        UserDefaults.standard.set(true, forKey: "setupComplete")
        self.provider = provider
        configured = true
    }

    func remove(_ provider: Provider) throws {
        try KeychainHelper.delete(provider)
        objectWillChange.send()
        UserDefaults.standard.removeObject(forKey: "saved.\(provider.id)")
        if provider == self.provider {
            configured = false
            UserDefaults.standard.set(false, forKey: "setupComplete")
        }
    }

    func check(_ text: String, mode: ToneContext) async throws -> String {
        let client = APIClient(provider: provider, model: model(for: provider))
        return try await client.checkGrammar(text: text, context: mode, apiKey: KeychainHelper.read(provider))
    }

    func show() {
        if window == nil {
            let view = SettingsView().environmentObject(self)
            let panel = NSWindow(contentViewController: NSHostingController(rootView: view))
            panel.styleMask = [.titled, .closable]
            panel.isRestorable = false
            panel.delegate = self
            panel.title = AppHeading.name + " Settings"
            panel.isReleasedWhenClosed = false
            panel.center()
            window = panel
        }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) { window = nil }

    func close() {
        window?.close()
        window = nil
    }
}
