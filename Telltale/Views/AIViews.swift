import SwiftUI

/// The answer to Explain, Diagnose or Clean Up: text or a list of suggestions, with the provider's name,
/// Copy, and Cancel while the CLI runs. Nothing here changes the Mac.
struct AIResultSheet: View {
    let store: AgentStore
    let request: AIRequest
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                GlyphTile(symbol: symbol, tint: .purple, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(request.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text("From \(request.provider)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding([.horizontal, .top], 20)
            .padding(.bottom, 12)

            Divider()

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .animation(.smooth, value: request.state)

            Divider()

            HStack {
                Label("Telltale doesn’t change anything by itself.", systemImage: "lock.shield")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if request.state == .running {
                    Button("Cancel", role: .cancel) { close() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    if let copyText {
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(copyText, forType: .string)
                        }
                    }
                    Button("Done") { close() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
        .frame(width: 560, height: 500)
    }

    private var symbol: String {
        switch request.kind {
        case .explain: "text.bubble.fill"
        case .diagnose: "stethoscope"
        case .cleanUp: "sparkles"
        }
    }

    @ViewBuilder
    private var content: some View {
        switch request.state {
        case .running:
            VStack(spacing: 10) {
                ProgressView()
                Text("Asking \(request.provider)…")
                    .foregroundStyle(.secondary)
                Text("This can take up to a minute and a half.")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        case .text(let text):
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(Self.blocks(text).enumerated()), id: \.offset) { _, block in
                        if block.isCode {
                            Text(block.text)
                                .font(.callout.monospaced())
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 6))
                        } else {
                            Text(Self.formatted(block.text))
                                .lineSpacing(2)
                        }
                    }
                }
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
        case .suggestions(let suggestions):
            if suggestions.isEmpty {
                ContentUnavailableView("Nothing to Clean Up", systemImage: "checkmark.circle",
                                       description: Text("\(request.provider) didn’t find anything worth a look."))
            } else {
                Form {
                    Section {
                        ForEach(suggestions) { suggestion in
                            SuggestionRow(suggestion: suggestion) {
                                store.selection = suggestion.selection
                                close()
                            }
                        }
                    } footer: {
                        Text("Each suggestion opens the item it’s about. Telltale doesn’t act on them for you.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .formStyle(.grouped)
            }
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn’t Get an Answer", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
                    .textSelection(.enabled)
            }
        }
    }

    private var copyText: String? {
        switch request.state {
        case .text(let text): text
        case .suggestions(let suggestions) where !suggestions.isEmpty:
            suggestions.map { "\($0.name): \($0.title). \($0.reason)" }.joined(separator: "\n")
        default: nil
        }
    }

    private func close() {
        store.dismissAIRequest()
        dismiss()
    }

    /// Prose and fenced code blocks, in order. A code block's language tag ("```xml") is dropped.
    static func blocks(_ text: String) -> [(text: String, isCode: Bool)] {
        text.components(separatedBy: "```").enumerated().compactMap { index, part in
            let isCode = index % 2 == 1
            var body = part
            if isCode, let newline = body.firstIndex(of: "\n"), !body[..<newline].contains(" ") {
                body = String(body[body.index(after: newline)...])
            }
            let trimmed = body.trimmingCharacters(in: .newlines)
            return trimmed.trimmingCharacters(in: .whitespaces).isEmpty ? nil : (trimmed, isCode)
        }
    }

    /// Inline Markdown (bold, code) rendered, line breaks kept as written.
    static func formatted(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    }
}

private struct SuggestionRow: View {
    let suggestion: CleanupSuggestion
    let open: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(suggestion.title)
                    .fontWeight(.medium)
                Text(suggestion.name)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                if !suggestion.reason.isEmpty {
                    Text(suggestion.reason)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Button("Show", action: open)
                .help("Open \(suggestion.name)")
        }
        .padding(.vertical, 3)
    }
}

/// "Explain…" for a routine's toolbar, shown only when AI is on.
struct ExplainButton: View {
    let store: AgentStore
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("Explain…", systemImage: "text.bubble")
        }
        .disabled(store.aiRequest?.state == .running)
        .help("Ask \(store.aiProviderTitle) what this does and when it runs")
    }
}
