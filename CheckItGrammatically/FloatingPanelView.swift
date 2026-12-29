import SwiftUI

struct ModePicker: View {
    @Binding var mode: ToneContext

    var body: some View {
        Menu {
            ForEach(ToneContext.allCases) { option in
                Button(option.rawValue) { mode = option }
            }
        } label: { Text(mode.rawValue) }
        .accessibilityLabel("Editing mode")
        .frame(width: 142)
        .background {
            ZStack {
                ForEach(Array(ToneContext.allCases.enumerated()), id: \.offset) { index, option in
                    Button("") { mode = option }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: .command)
                }
            }.opacity(0).allowsHitTesting(false).accessibilityHidden(true)
        }
        .help("Command-1 through Command-4")
    }
}

struct Correction: View {
    let original: String
    let result: String
    @State private var changes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Preview", selection: $changes) {
                    Text("Result").tag(false)
                    Text("Changes").tag(true)
                }.labelsHidden().pickerStyle(.segmented).fixedSize()
                .help("Switch preview with Command-D")
                .background(Button("") { changes.toggle() }.keyboardShortcut("d").opacity(0).accessibilityHidden(true))
                if original == result {
                    Text("No changes needed").foregroundStyle(.secondary)
                }
            }
            ResultText(text: changes && original != result ? Self.diff(original, result) : Self.plain(result))
                .id(changes)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    static func plain(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.foregroundColor: NSColor.labelColor])
    }

    static func diff(_ before: String, _ after: String) -> NSAttributedString {
        func tokens(_ value: String) -> [String] {
            let regex = try! NSRegularExpression(pattern: #"[\p{L}\p{M}\p{N}]+|\s+|."#)
            let string = value as NSString
            return regex.matches(in: value, range: NSRange(location: 0, length: string.length))
                .map { string.substring(with: $0.range) }
        }
        let a = tokens(before), b = tokens(after)
        var deleted = Set<Int>(), added = Set<Int>()
        // Bound the cost of a worst-case diff on punctuation-heavy inputs.
        if a.count + b.count > 3000 {
            let comparison = NSMutableAttributedString(string: before, attributes: [
                .strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: NSColor.secondaryLabelColor
            ])
            comparison.append(plain("\n\n" + after))
            return comparison
        }
        for change in b.difference(from: a) {
            switch change {
            case .remove(let offset, _, _): deleted.insert(offset)
            case .insert(let offset, _, _): added.insert(offset)
            }
        }
        let output = NSMutableAttributedString()
        var i = 0, j = 0
        while i < a.count || j < b.count {
            let start = i
            while deleted.contains(i) { i += 1 }
            if i > start {
                output.append(NSAttributedString(string: a[start..<i].joined(), attributes: [
                    .strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: NSColor.secondaryLabelColor
                ]))
                if added.contains(j) { output.append(plain(" ")) }
            }
            let next = j
            while added.contains(j) { j += 1 }
            if j > next {
                output.append(NSAttributedString(string: b[next..<j].joined(), attributes: [
                    .backgroundColor: NSColor.systemGreen.withAlphaComponent(0.18),
                    .underlineStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: NSColor.labelColor
                ]))
            }
            if i < a.count, j < b.count {
                output.append(plain(b[j]))
                i += 1
                j += 1
            }
        }
        return output
    }
}

struct FloatingPanelView: View {
    @EnvironmentObject private var settings: SettingsStore
    let selection: Selection?
    let failure: SelectionFailure?
    let dismiss: () -> Void
    @State private var mode = ToneContext.grammar
    @State private var output = ""
    @State private var error = ""
    @State private var replacing = false
    @State private var copyOnly = false
    @State private var copied = false
    @State private var retry = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                AppHeading()
                Spacer()
                if selection != nil { ModePicker(mode: $mode).disabled(replacing) }
            }
            if let selection {
                Group {
                    if !output.isEmpty {
                        Correction(original: selection.text, result: output)
                            .id("\(mode.id)-\(retry)")
                    } else if error.isEmpty {
                        HStack {
                            ProgressView().controlSize(.small)
                            Text("Checking with \(settings.provider.rawValue)…").foregroundStyle(.secondary)
                        }
                    } else { Text(error) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                if !output.isEmpty && !error.isEmpty { Text(error).font(.callout) }
            } else {
                Text(failure?.localizedDescription ?? "")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            HStack {
                Button("Close", action: dismiss).keyboardShortcut(.cancelAction)
                Spacer()
                if failure == .permission {
                    Button("Open Accessibility") {
                        dismiss()
                        AccessibilityPermission.requestWithPrompt()
                        AccessibilityPermission.openSystemSettings()
                    }.keyboardShortcut(.defaultAction)
                } else if !error.isEmpty && output.isEmpty {
                    Button("Settings…") { dismiss(); settings.show() }.keyboardShortcut(",")
                }
                if selection != nil && output.isEmpty && !error.isEmpty {
                    Button("Retry") { retry += 1 }.keyboardShortcut(.defaultAction)
                }
                if let selection, !output.isEmpty, output != selection.text {
                    Button(copied ? "Copied" : "Copy") {
                        NSPasteboard.general.clearContents()
                        copied = NSPasteboard.general.setString(output, forType: .string)
                    }.keyboardShortcut("c", modifiers: [.shift, .command])
                    Button("Replace") { replace(selection) }
                        .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction).disabled(copyOnly)
                }
            }.disabled(replacing)
        }
        .padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task(id: "\(mode.id)-\(retry)") {
            guard let selection else { return }
            output = ""
            error = ""
            copied = false
            do {
                let text = try await settings.check(selection.text, mode: mode)
                if !Task.isCancelled { output = text }
            } catch {
                if !Task.isCancelled { self.error = APIError.message(error) }
            }
        }
    }

    private func replace(_ selection: Selection) {
        replacing = true
        Task {
            do {
                try await SelectionService.replace(selection, with: output)
                dismiss()
            } catch {
                copyOnly = true
                self.error = ((error as? SelectionFailure) ?? .changed).localizedDescription
                replacing = false
            }
        }
    }
}
