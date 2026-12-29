import SwiftUI
import KeyboardShortcuts
import ServiceManagement

struct SettingsView: View {
    @EnvironmentObject private var settings: SettingsStore
    @State private var provider = Provider.openai
    @State private var model = ""
    @State private var input = ""
    @State private var custom = false
    @State private var feedback = ""
    @State private var testing = false
    @State private var login = SMAppService.mainApp.status
    @State private var confirmRemove = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(settings.configured ? AppHeading.name : "Set up Check it Grammatically").font(.title2.bold())
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 14) {
                GridRow {
                    Text("Provider")
                    Picker("Provider", selection: $provider) {
                        ForEach(Provider.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.segmented)
                }
                GridRow {
                    Text("Model")
                    HStack {
                        if custom { TextField("Model ID", text: $model).textFieldStyle(.roundedBorder) }
                        Menu(custom ? "Models" : model) {
                            ForEach(provider.models, id: \.self) { id in
                                Button(id) { model = id; custom = false }
                            }
                            Divider()
                            Button("Custom model…") { model = ""; custom = true }
                        }.frame(maxWidth: custom ? 100 : .infinity, alignment: .leading)
                    }
                }
            }
            .disabled(testing)
            VStack(spacing: 7) {
                HStack {
                    Text("API key")
                    Spacer()
                    Link("Get API key", destination: provider.keyPage)
                        .font(.callout)
                        .help("Create a key with \(provider.rawValue)")
                }
                HStack {
                    SecureField(settings.hasSavedKey(provider) ? "Use saved key" : "Enter your key", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .accessibilityLabel("\(provider.rawValue) API key")
                    Button(testing ? "Testing…" : "Test key", action: test)
                        .keyboardShortcut("t", modifiers: .command)
                }
                if settings.hasSavedKey(provider) {
                    HStack {
                        Spacer()
                        if confirmRemove {
                            Button("Keep") { confirmRemove = false }
                            Button("Delete key", role: .destructive, action: remove)
                        } else {
                            Button("Remove key") { confirmRemove = true }.buttonStyle(.link)
                        }
                    }
                }
            }
            .disabled(testing)
            Text(provider == .openrouter
                 ? "Your key is saved in Keychain. Pasted text goes through OpenRouter to the model provider. API charges may apply."
                 : "Your key is saved in Keychain. Pasted text goes to \(provider.rawValue) for checking. API charges may apply.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            HStack {
                Text("Check selection").fontWeight(.medium)
                Spacer()
                KeyboardShortcuts.Recorder(for: .checkSelection)
            }
            Toggle("Open at login", isOn: Binding(
                get: { login == .enabled || login == .requiresApproval },
                set: setLogin
            ))
            if login == .requiresApproval {
                Button("Allow in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            HStack(spacing: 12) {
                Text(feedback).font(.callout).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                Button("Cancel") { settings.close() }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent).disabled(testing || confirmRemove)
            }.frame(height: 48)
        }
        .padding(24).frame(width: 504)
        .onAppear {
            provider = settings.provider
            load()
        }
        .onDisappear { input = "" }
        .onChange(of: provider) { _, _ in load() }
        .onChange(of: input) { _, _ in feedback = "" }
        .onChange(of: model) { _, _ in feedback = "" }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            login = SMAppService.mainApp.status
        }
    }

    private func setLogin(_ enabled: Bool) {
        let service = SMAppService.mainApp
        do {
            if enabled { try service.register() } else { try service.unregister() }
            feedback = ""
        } catch {
            feedback = "Couldn’t update Login Items. Check System Settings."
        }
        login = service.status
    }

    private var key: String { input.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func load() {
        input = ""
        model = settings.model(for: provider)
        custom = !provider.models.contains(model)
        feedback = ""
        confirmRemove = false
    }

    private func test() {
        testing = true
        feedback = ""
        Task {
            defer { testing = false }
            do {
                let credential = try key.isEmpty ? KeychainHelper.read(provider) : key
                try await APIClient(provider: provider, model: model).testKey(credential)
                feedback = provider == .openrouter ? "Key accepted." : "Key accepted. Model available."
            } catch { feedback = APIError.message(error) }
        }
    }

    private func save() {
        do {
            try settings.save(provider, model: model, key: key)
            input = ""
            settings.close()
        } catch { feedback = APIError.message(error) }
    }

    private func remove() {
        confirmRemove = false
        do {
            try settings.remove(provider)
            input = ""
            feedback = "Key removed."
        } catch { feedback = APIError.message(error) }
    }
}
