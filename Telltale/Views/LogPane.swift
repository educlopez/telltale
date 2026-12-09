import SwiftUI

/// The tail of a routine's output or error log, refreshed whenever launchd writes to it.
struct LogPane: View {
    let item: AgentItem
    @State private var which = LogKind.output
    @State private var snapshot: LogSnapshot?

    enum LogKind: String, CaseIterable, Identifiable {
        case output, errors
        var id: Self { self }
        var title: String { self == .output ? "Output" : "Errors" }
    }

    private var path: String? {
        which == .output ? item.definition.stdoutPath : item.definition.stderrPath
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Log", selection: $which.animation(.smooth)) {
                    ForEach(LogKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                if let snapshot, snapshot.exists {
                    Text(snapshot.size.formatted(.byteCount(style: .file)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                if let path, FileManager.default.fileExists(atPath: path) {
                    Button("Open in Console", systemImage: "arrow.up.forward.app") {
                        NSWorkspace.shared.open([URL(fileURLWithPath: path)],
                                                withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Console.app"),
                                                configuration: .init())
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Open in Console")
                }
            }

            content
                .frame(height: 300)
                .clipShape(.rect(cornerRadius: 8, style: .continuous))
                .transition(.opacity)
        }
        .task(id: "\(path ?? "")|\(item.lastActivity?.timeIntervalSince1970 ?? 0)") {
            guard let path else { snapshot = nil; return }
            let fresh = await LogReader.tail(path)
            withAnimation(.smooth) { snapshot = fresh }
        }
        .onAppear {
            // Open on the errors only when the last run failed.
            which = item.health.needsAttention || item.definition.stdoutPath == nil ? .errors : .output
        }
    }

    @ViewBuilder
    private var content: some View {
        if path == nil {
            placeholder("No Log", "The plist doesn’t set \(which == .output ? "StandardOutPath" : "StandardErrorPath").")
        } else if let snapshot, !snapshot.exists {
            placeholder("No Log Yet", "The routine hasn’t written to this file.")
        } else if let snapshot, snapshot.text.isEmpty {
            placeholder(which == .errors ? "No Errors" : "Empty Log", which == .errors ? "Nothing has been written to the error log." : "The routine writes nothing here.")
        } else if let snapshot {
            // Long lines wrap so each timestamp stays visible; the bottom anchor keeps the newest lines in view.
            ScrollView(.vertical) {
                Text(snapshot.text)
                    .font(.system(size: 11, design: .monospaced))
                    .lineSpacing(2)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .defaultScrollAnchor(.bottom)
            .id(snapshot.path)
            .background(.background.secondary)
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func placeholder(_ title: LocalizedStringKey, _ message: String) -> some View {
        ContentUnavailableView(title, systemImage: "text.page", description: Text(message))
            .background(.background.secondary)
    }
}
