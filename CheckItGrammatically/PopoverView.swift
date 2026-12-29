import SwiftUI

struct AppHeading: View {
    static let name = "Check it Grammatically"

    var body: some View {
        Text(Self.name).font(.system(size: 15, weight: .semibold)).fixedSize()
    }
}

struct PopoverView: View {
    @EnvironmentObject private var settings: SettingsStore
    @ObservedObject var session: MenuSession
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                AppHeading()
                Spacer()
                ModePicker(mode: Binding(get: { session.mode }, set: session.choose))
            }
            ZStack(alignment: .topLeading) {
                if session.input.isEmpty {
                    Text(session.result.isEmpty ? "Paste to check, or type and press ⌘Return." : "Paste or type new text.")
                        .font(.system(size: 15)).foregroundStyle(.secondary)
                        .padding(.horizontal, 12).padding(.top, 10)
                        .allowsHitTesting(false)
                }
                MenuEditor(session: session)
            }
            .frame(minHeight: 64, maxHeight: session.result.isEmpty ? .infinity : 64)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary).allowsHitTesting(false))
            if !session.result.isEmpty {
                Correction(original: session.original, result: session.result)
                    .id(session.resultID)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if !session.error.isEmpty {
                Text(session.error).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 10) {
                if settings.configured {
                    Button("Settings…", action: openSettings).keyboardShortcut(",")
                }
                Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
                Spacer()
                if !session.input.isEmpty || !session.result.isEmpty {
                    Button("Clear") { session.clear() }
                }
                if session.busy {
                    ProgressView().controlSize(.small)
                    Text("Checking…").foregroundStyle(.secondary)
                } else if !session.result.isEmpty {
                    Button(session.copied ? "Copied" : "Copy") { session.copy() }
                        .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                } else if !settings.configured {
                    Button("Add API key…", action: openSettings).keyboardShortcut(",")
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Check") { session.submit() }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.return, modifiers: .command)
                        .disabled(!session.hasText)
                }
            }
        }
        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
