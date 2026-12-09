import AppKit
import UniformTypeIdentifiers
import SwiftUI

/// The lines tools and installers added to shell startup files, grouped by file. Read-only.
struct ShellStartupView: View {
    let store: AgentStore

    var body: some View {
        Form {
            Section {
                HStack(spacing: 16) {
                    GlyphTile(symbol: "apple.terminal.fill", tint: .gray, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Shell Startup")
                            .font(.title2.weight(.semibold))
                        Text(headline)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    ReadOnlyBadge(title: "Read-Only")
                }
                .padding(.vertical, 6)
            }
            if store.shellFiles.isEmpty {
                Section {
                    Text(store.footprintScanned || store.isDemo ? "No shell startup files in your home folder." : "Reading your shell files…")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(store.shellFiles) { file in
                Section {
                    if file.lines.isEmpty {
                        Text("Nothing a tool added.").foregroundStyle(.secondary)
                    }
                    ForEach(file.lines) { ShellLineRow(line: $0) }
                } header: {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(file.name).font(.headline.monospaced())
                            Text(caption(file)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Open in Editor") { openInEditor(file.path) }
                            .controlSize(.small)
                            .help("Open \(file.name) in your text editor")
                    }
                }
            }
            Section {
            } footer: {
                Text("Telltale reads these files and the files they source, one level down. Values that look like keys, tokens or passwords are hidden. To change a line, edit the file.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Shell Startup")
        .navigationSubtitle(headline)
    }

    private var headline: String {
        let lines = store.shellFiles.reduce(0) { $0 + $1.lines.count }
        let files = store.shellFiles.count
        return "\(lines == 1 ? "1 line" : "\(lines) lines") from tools in \(files == 1 ? "1 file" : "\(files) files")"
    }

    private func caption(_ file: ShellFile) -> String {
        var parts = [file.lineCount == 1 ? "1 line" : "\(file.lineCount) lines"]
        if let parent = file.sourcedBy { parts.append("sourced by \(WorktreeFormat.path(parent))") }
        if let modified = file.modified { parts.append("changed \(modified.formatted(.relative(presentation: .named)))") }
        return parts.joined(separator: " · ")
    }

    private func openInEditor(_ path: String) {
        // The same as `open -t`: the default text editor, never Terminal.
        guard let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText) else { return }
        NSWorkspace.shared.open([URL(fileURLWithPath: path)], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }
}

struct ShellLineRow: View {
    let line: ShellLine

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(line.number)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(minWidth: 26, alignment: .trailing)
            Text(line.text)
                .font(.callout.monospaced())
                .lineLimit(2)
                .truncationMode(.middle)
                .textSelection(.enabled)
            Spacer(minLength: 8)
            if let tool = line.tool {
                InfoChip(title: tool, symbol: "shippingbox")
            }
            Label(line.kind.title, systemImage: line.kind.symbol)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(minWidth: 70, alignment: .leading)
        }
    }
}
