import Foundation

// MARK: AI through the user's own CLIs

extension AgentStore {
    /// Settings > AI: off until the user turns it on.
    var aiEnabled: Bool {
        get { access(keyPath: \.aiEnabled); return defaults.bool(forKey: "aiEnabled") }
        set { withMutation(keyPath: \.aiEnabled) { defaults.set(newValue, forKey: "aiEnabled") } }
    }

    /// The CLI the user picked in Settings > AI.
    var aiProvider: AIProvider? {
        get { access(keyPath: \.aiProvider); return defaults.string(forKey: "aiProvider").flatMap(AIProvider.init(rawValue:)) }
        set { withMutation(keyPath: \.aiProvider) { defaults.set(newValue?.rawValue, forKey: "aiProvider") } }
    }

    /// Whether the AI buttons show: on, and a provider picked.
    var aiAvailable: Bool { aiEnabled && aiProvider != nil }

    /// "Claude Code", for button titles.
    var aiProviderTitle: String { aiProvider?.title ?? "AI" }

    /// Looks for the CLIs, off the main actor. Demo mode shows one sample CLI and runs nothing.
    func detectAI() async {
        guard !isDetectingAI else { return }
        if isDemo {
            aiCLIs = [DetectedCLI(provider: .claude, path: "/usr/local/bin/claude", version: "2.1.0")]
            if aiProvider == nil { aiProvider = .claude }
            return
        }
        isDetectingAI = true
        defer { isDetectingAI = false }
        let found = await AIRunner.detectAll()
        aiCLIs = found
        // Only a first recommendation: a saved choice is never switched to another provider, even
        // when its CLI is missing for now. It shows as not found until the user picks another one.
        if aiProvider == nil { aiProvider = found.first?.provider }
    }

    /// The picked CLI, looked for first when Telltale has not looked yet.
    private func resolvedCLI() async throws -> DetectedCLI {
        guard aiEnabled, let provider = aiProvider else { throw AIError.notEnabled }
        if aiCLIs == nil { await detectAI() }
        guard let cli = aiCLIs?.first(where: { $0.provider == provider }) else { throw AIError.notFound(provider.title) }
        return cli
    }

    // MARK: Explain and Diagnose

    func explain(_ item: AgentItem) {
        let definition = item.definition
        startAIRequest(.explain, subject: definition.displayName) {
            let plist = await AIContextReader.plistText(at: definition.plistURL)
            return AIPrompt.explain(kind: "launchd routine (a LaunchAgent in ~/Library/LaunchAgents)", name: definition.displayName,
                                    details: "Plist:\n```xml\n\(plist)\n```")
        }
    }

    func explain(_ routine: SystemRoutine) {
        let definition = routine.definition
        let kind = routine.kind == .daemon ? "system launchd daemon (in /Library/LaunchDaemons, runs as root)" : "system launchd agent (in /Library/LaunchAgents, runs for every user)"
        startAIRequest(.explain, subject: definition.displayName) {
            let plist = await AIContextReader.plistText(at: definition.plistURL)
            return AIPrompt.explain(kind: kind, name: definition.displayName, details: "Plist:\n```xml\n\(plist)\n```")
        }
    }

    func explain(_ job: CronJob) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let line = AIPrompt.redactLine("\(job.expression) \(job.command)", home: home)
        startAIRequest(.explain, subject: job.displayName) {
            AIPrompt.explain(kind: "cron job (a line in the user’s crontab)", name: job.displayName, details: "Crontab line:\n```\n\(line)\n```")
        }
    }

    /// Sends the plist, exit code, its explanation and the log tail of a failing or broken routine.
    func diagnose(_ item: AgentItem) {
        let definition = item.definition
        let code = item.status.lastExitCode
        let explanation: String? = switch item.health {
        case .broken(let reason): reason
        default: code.map(ExitCodeExplanation.explain)
        }
        startAIRequest(.diagnose, subject: definition.displayName) {
            async let plist = AIContextReader.plistText(at: definition.plistURL)
            async let logs = AIContextReader.logTails(stdout: definition.stdoutPath, stderr: definition.stderrPath)
            return AIPrompt.diagnose(name: definition.displayName, plist: await plist, exitCode: code, explanation: explanation, logs: await logs)
        }
    }

    // MARK: Clean Up

    /// The user's routines and the left-over worktrees, one redacted line each.
    var cleanupEntries: [CleanupEntry] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let routines = myItems.enumerated().map { index, item in
            let definition = item.definition
            let last = item.lastActivity.map { "last run \($0.formatted(.relative(presentation: .named)))" } ?? "never ran"
            let summary = "routine “\(definition.displayName)” (\(definition.label)) | health: \(item.health.title) | \(last) | runs: \(ScheduleDescription.describe(definition.triggers))"
            return CleanupEntry(id: "r\(index + 1)", summary: AIPrompt.redactLine(summary, home: home),
                                selection: item.id, name: definition.displayName)
        }
        let trees = leftOverWorktrees.enumerated().map { index, tree in
            var parts = ["worktree \(tree.name) of \(tree.repositoryName)", "branch: \(tree.branch ?? "detached")"]
            parts.append("flagged: \(tree.leftOverReasons().joined(separator: ", "))")
            parts.append(tree.canRemove ? "can be removed safely" : "has changes or is locked")
            if let size = worktreeSizes[tree.path] { parts.append("size: \(WorktreeFormat.size(size))") }
            return CleanupEntry(id: "w\(index + 1)",
                                summary: AIPrompt.redactLine(parts.joined(separator: " | "), home: home),
                                selection: Self.worktreesID, name: tree.name)
        }
        return routines + trees
    }

    func cleanUp() {
        let entries = cleanupEntries
        guard !entries.isEmpty else {
            aiRequest = AIRequest(kind: .cleanUp, subject: nil, provider: aiProviderTitle, state: .suggestions([]))
            return
        }
        startAIRequest(.cleanUp, subject: nil, entries: entries) { AIPrompt.cleanUp(entries: entries) }
    }

    // MARK: Create

    /// Asks the CLI for a routine matching a description. The answer only fills the sheet; the user still presses Create.
    func suggestRoutine(from description: String) async throws -> RoutineSuggestion {
        let text: String
        if isDemo {
            #if DEBUG
            try await Task.sleep(for: .seconds(1))
            text = DemoData.aiRoutineReply
            #else
            throw AIError.notEnabled
            #endif
        } else {
            let cli = try await resolvedCLI()
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            text = try await AIRunner.ask(cli, prompt: AIPrompt.create(description: AIPrompt.redactLine(description, home: home)))
        }
        return try RoutineSuggestion.decode(text)
    }

    // MARK: Requests

    /// Stops the request in flight. The CLI process is terminated.
    func cancelAI() {
        aiTask?.cancel()
        aiTask = nil
    }

    func dismissAIRequest() {
        cancelAI()
        aiRequest = nil
    }

    private func startAIRequest(_ kind: AIRequest.Kind, subject: String?, entries: [CleanupEntry] = [],
                                prompt: @escaping @Sendable () async -> String) {
        cancelAI()
        let request = AIRequest(kind: kind, subject: subject, provider: aiProviderTitle)
        aiRequest = request
        let demo = isDemo
        aiTask = Task {
            let state: AIRequest.State
            do {
                let reply: String
                if demo {
                    #if DEBUG
                    try await Task.sleep(for: .seconds(1))
                    reply = DemoData.aiReply(kind, firstEntry: entries.first?.id ?? "r1")
                    #else
                    throw AIError.notEnabled
                    #endif
                } else {
                    let cli = try await resolvedCLI()
                    reply = try await AIRunner.ask(cli, prompt: await prompt())
                }
                state = kind == .cleanUp ? .suggestions(try CleanupSuggestion.decode(reply, entries: entries)) : .text(reply)
            } catch is CancellationError {
                return
            } catch AIError.cancelled {
                return
            } catch {
                state = .failed(error.localizedDescription)
            }
            // A newer request, or a closed sheet, wins.
            guard aiRequest?.id == request.id else { return }
            aiRequest?.state = state
        }
    }
}

#if DEBUG
extension DemoData {
    static let aiRoutineReply = """
    {"name": "Back Up Photos", "label": "com.user.back-up-photos", "command": "rsync -a ~/Pictures/ /Volumes/Backup/Pictures/", \
    "program": null, "schedule": {"calendar": [{"minute": 30, "hour": 7, "day": null, "weekday": 1, "month": null}], "intervalSeconds": null, "runAtLoad": false}}
    """

    static func aiReply(_ kind: AIRequest.Kind, firstEntry: String = "r1") -> String {
        switch kind {
        case .explain:
            "This routine downloads last month’s invoices from your accounts into ~/Documents/Invoices.\n\nIt runs on the first day of every month at 9:00. If the Mac is asleep then, launchd runs it when the Mac wakes."
        case .diagnose:
            "**Likely cause:** the script exits with code 1 because it can’t find `node`. launchd starts it with a minimal PATH, so tools from Homebrew aren’t found.\n\n**Suggested fix:** use the full path to node in the script, or add a PATH to the plist:\n\n```xml\n<key>EnvironmentVariables</key>\n<dict>\n  <key>PATH</key>\n  <string>/opt/homebrew/bin:/usr/bin:/bin</string>\n</dict>\n```"
        case .cleanUp:
            #"{"suggestions": [{"id": "\#(firstEntry)", "title": "Turn off this routine", "reason": "It has failed on every run this week."}]}"#
        }
    }
}
#endif
