import AppKit
import SwiftUI

/// Git worktrees under the code folders, what each one holds, and which ones look left over.
struct WorktreesView: View {
    let store: AgentStore
    /// Off in snapshot tests, which render sample data and must not run git.
    var scansItself = true

    private var leftOver: [Worktree] { store.worktrees.filter { $0.isLeftOver() } }
    private var others: [Worktree] { store.worktrees.filter { !$0.isLeftOver() } }

    var body: some View {
        Form {
            Section { header }
            if store.worktrees.isEmpty {
                Section {
                    if store.isScanningWorktrees || store.lastWorktreeScan == nil {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text("Looking for worktrees…").foregroundStyle(.secondary)
                        }
                    } else {
                        Text("No linked worktrees in \(folders).").foregroundStyle(.secondary)
                    }
                }
            }
            if !leftOver.isEmpty {
                Section {
                    ForEach(leftOver) { WorktreeRow(store: store, worktree: $0) }
                } header: {
                    Text("Probably Left Over")
                } footer: {
                    Text("Clean with the branch merged or deleted upstream, no commits for 14 days, or made by an agent session.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if !others.isEmpty {
                Section {
                    ForEach(others) { WorktreeRow(store: store, worktree: $0) }
                } header: {
                    Text("In Use")
                }
            }
            Section {
            } footer: {
                Text("Telltale looks for repositories up to four folders deep in \(folders). Change the folders in Settings. Remove Worktree runs git worktree remove, then git worktree prune, and only for worktrees with no changes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Worktrees")
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItem {
                Button {
                    Task { await store.refreshWorktrees() }
                } label: {
                    Label("Scan Again", systemImage: "arrow.clockwise")
                }
                .disabled(store.isScanningWorktrees)
                .help("Look for worktrees again")
            }
        }
        .task {
            guard scansItself, store.lastWorktreeScan == nil else { return }
            await store.refreshWorktrees()
        }
        .confirmationDialog(
            "Remove the worktree “\(store.pendingWorktreeRemoval?.name ?? "")”?",
            isPresented: Binding(get: { store.pendingWorktreeRemoval != nil }, set: { if !$0 { store.pendingWorktreeRemoval = nil } }),
            presenting: store.pendingWorktreeRemoval
        ) { worktree in
            Button("Remove Worktree", role: .destructive) { Task { await store.removeWorktree(worktree) } }
            Button("Cancel", role: .cancel) {}
        } message: { worktree in
            Text(Self.confirmation(for: worktree, size: store.worktreeSizes[worktree.path]))
        }
    }

    private var folders: String {
        store.codeFolders.map(WorktreeFormat.path).joined(separator: ", ")
    }

    private var subtitle: String {
        let count = store.worktrees.count
        return count == 1 ? "1 worktree" : "\(count) worktrees"
    }

    private var header: some View {
        HStack(spacing: 16) {
            GlyphTile(symbol: "arrow.triangle.branch", tint: .purple, size: 64)
            VStack(alignment: .leading, spacing: 4) {
                Text("Worktrees")
                    .font(.title2.weight(.semibold))
                Text(headline)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .contentTransition(.interpolate)
            }
            Spacer()
            if store.reclaimableKilobytes > 0 {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(WorktreeFormat.size(store.reclaimableKilobytes))
                        .font(.title3.weight(.semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("Reclaimable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 6)
        .animation(.smooth, value: store.reclaimableKilobytes)
    }

    private var headline: String {
        if store.worktrees.isEmpty { return "Worktrees agents and you create next to your repositories." }
        let flagged = leftOver.count
        let total = store.worktrees.count == 1 ? "1 worktree" : "\(store.worktrees.count) worktrees"
        return flagged == 0 ? "\(total), none left over." : "\(total), \(flagged) probably left over."
    }

    /// Names the path, branch and size, so the user knows exactly what goes.
    static func confirmation(for worktree: Worktree, size: Int64?) -> String {
        var text = "Telltale runs git worktree remove on \(WorktreeFormat.path(worktree.path))"
        if let branch = worktree.branch {
            text += ", on branch \(branch)"
        } else if let head = worktree.head {
            text += ", detached at \(head.prefix(7))"
        }
        if let size { text += ", which takes \(WorktreeFormat.size(size))" }
        text += ". The folder is deleted, with its rebuildable folders such as node_modules."
        if worktree.branch != nil {
            text += " The branch and its commits stay in \(worktree.repositoryName)."
        } else if worktree.isDetached && worktree.headIsReachable {
            text += " Its commit is on a branch or tag, so it stays in \(worktree.repositoryName)."
        }
        return text
    }
}

struct WorktreeRow: View {
    let store: AgentStore
    let worktree: Worktree

    private var size: Int64? { store.worktreeSizes[worktree.path] }
    private var isMeasuring: Bool { store.measuringWorktrees.contains(worktree.path) }
    private var isRemoving: Bool { store.removingWorktrees.contains(worktree.path) }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            GlyphTile(symbol: worktree.isAgentWorktree ? "sparkles" : "arrow.triangle.branch",
                      tint: worktree.isLeftOver() ? .orange : .purple, size: 32)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(worktree.branch ?? "Detached at \(worktree.head?.prefix(7) ?? "")")
                        .fontWeight(.medium)
                        .lineLimit(1)
                    Text(worktree.repositoryName)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(WorktreeFormat.path(worktree.path))
                    .font(.callout.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(worktree.path)
                HStack(spacing: 6) {
                    stateChip
                    if worktree.isMerged {
                        InfoChip(title: "Merged", symbol: "arrow.triangle.merge")
                    } else if worktree.upstreamGone {
                        InfoChip(title: "Deleted upstream", symbol: "icloud.slash")
                    } else if worktree.existsOnRemote {
                        InfoChip(title: "On remote", symbol: "icloud")
                    } else if worktree.branch != nil {
                        InfoChip(title: "Local only", symbol: "internaldrive")
                    }
                    if let last = worktree.lastCommit {
                        Text("Last commit \(last.formatted(.relative(presentation: .named)))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                let reasons = worktree.leftOverReasons()
                if !reasons.isEmpty {
                    WarningChip(title: "Left over: " + reasons.joined(separator: ", "), symbol: "archivebox")
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                Group {
                    if let size {
                        Text(WorktreeFormat.size(size))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    } else if isMeasuring {
                        ProgressView().controlSize(.small).help("Measuring…")
                    } else {
                        Text("–").foregroundStyle(.tertiary)
                    }
                }
                .font(.callout)
                actions
            }
        }
        .padding(.vertical, 4)
        .opacity(isRemoving ? 0.5 : 1)
        .contextMenu {
            Button("Reveal in Finder", systemImage: "folder") { reveal() }
                .disabled(worktree.isMissing)
            Button("Open in Terminal", systemImage: "apple.terminal") { openInTerminal() }
                .disabled(worktree.isMissing)
            Button("Copy Path", systemImage: "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(worktree.path, forType: .string)
            }
            if worktree.canRemove {
                Divider()
                Button("Remove Worktree…", systemImage: "trash", role: .destructive) { store.requestRemove(worktree) }
            }
        }
    }

    @ViewBuilder
    private var stateChip: some View {
        if worktree.isMissing {
            WarningChip(title: "Folder gone", symbol: "questionmark.folder")
        } else if worktree.isLocked {
            InfoChip(title: "Locked", symbol: "lock.fill")
        } else if worktree.isClean == true {
            InfoChip(title: "Clean", symbol: "checkmark.circle")
        } else if worktree.isClean == false {
            if worktree.changedFiles > 0 {
                WarningChip(title: worktree.changedFiles == 1 ? "1 change" : "\(worktree.changedFiles) changes", symbol: "pencil.circle")
            }
            if worktree.ignoredAtRisk > 0 {
                WarningChip(title: worktree.ignoredAtRisk == 1 ? "1 ignored file" : "\(worktree.ignoredAtRisk) ignored files", symbol: "eye.slash")
                    .help("Files git ignores, such as a .env, that removing the worktree would delete")
            }
        }
        if worktree.isDetached && !worktree.headIsReachable {
            WarningChip(title: "Commit on no branch", symbol: "exclamationmark.triangle")
                .help("Detached on a commit no branch or tag holds. Removing the worktree would lose it.")
        }
    }

    @ViewBuilder
    private var actions: some View {
        if isRemoving {
            ProgressView().controlSize(.small)
        } else if worktree.canRemove {
            Button("Remove Worktree…") { store.requestRemove(worktree) }
                .help(worktree.branch != nil ? "Delete this worktree’s folder with git. Its branch and commits stay." : "Delete this worktree’s folder with git. Its commit is on a branch or tag.")
        } else if !worktree.isMissing {
            HStack(spacing: 6) {
                Button("Reveal in Finder") { reveal() }
                Button("Open in Terminal") { openInTerminal() }
            }
            .help(worktree.isClean == false ? "It has changes, so Telltale won’t remove it"
                  : (worktree.isDetached && !worktree.headIsReachable) ? "Its commit is on no branch, so Telltale won’t remove it" : "")
        }
    }

    private func reveal() {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: worktree.path)])
    }

    private func openInTerminal() {
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else { return }
        NSWorkspace.shared.open([URL(fileURLWithPath: worktree.path)], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}
