#if DEBUG
import Foundation

/// Sample agents, worktrees, shell lines and a week of activity for `--demo` and snapshot tests.
/// Nothing here reads a real config.
nonisolated extension DemoData {
    static let home = "/Users/example"

    private static func ago(days: Double = 0, hours: Double = 0) -> Date {
        Date.now.addingTimeInterval(-(days * 86400 + hours * 3600))
    }

    static var agentTools: [AgentTool] {
        let claude = "claude-code"
        let config = "\(home)/.claude.json"
        let settings = "\(home)/.claude/settings.json"
        var claudeItems: [FootprintItem] = [
            FootprintItem(tool: claude, kind: .instructions, name: "CLAUDE.md", summary: "48 lines", path: "\(home)/.claude/CLAUDE.md", modified: ago(days: 3), size: 2_310),
            FootprintParser.mcpServer(name: "github", config: ["type": "http", "url": "https://api.githubcopilot.com/mcp/", "headers": ["Authorization": "x"]],
                                      tool: claude, path: config, scope: nil, modified: ago(days: 12)),
            FootprintParser.mcpServer(name: "linear", config: ["type": "http", "url": "https://mcp.linear.app/mcp"], tool: claude, path: config, scope: nil, modified: ago(days: 2)),
            FootprintParser.mcpServer(name: "postgres", config: ["command": "npx", "args": ["-y", "@modelcontextprotocol/server-postgres"], "env": ["DATABASE_URL": "x"]],
                                      tool: claude, path: config, scope: "\(home)/Developer/shop", modified: ago(days: 5)),
        ]
        claudeItems += FootprintParser.hooks([
            "hooks": [
                "PreToolUse": [["matcher": "Bash", "hooks": [["type": "command", "command": "~/.claude/hooks/guard-rm.sh"]]]],
                "Stop": [["hooks": [["type": "command", "command": "afplay /System/Library/Sounds/Glass.aiff"]]]],
            ],
        ], tool: claude, path: settings, modified: ago(hours: 20))
        claudeItems += [
            FootprintItem(tool: claude, kind: .plugin, name: "swift-lsp@claude-plugins-official", summary: "Version 1.0.3 · On",
                          facts: [FootprintFact(label: "Version", value: "1.0.3")], path: "\(home)/.claude/plugins/cache/swift-lsp", modified: ago(days: 9), size: 184_000),
        ]
        let skills: [(String, String)] = [
            ("release-notes", "Write release notes from merged pull requests."),
            ("swift-testing", "Write Swift Testing tests with @Test and #expect."),
            ("pr-body", "Template and rules for the body of a pull request."),
            ("sql-review", "Review a migration before it runs in production."),
            ("changelog", "Keep CHANGELOG.md in step with tags."),
            ("figma-to-swiftui", "Turn a Figma frame into a SwiftUI view."),
            ("screenshot-diff", "Compare two screenshots and list what changed."),
            ("api-docs", "Generate reference docs for a REST API."),
            ("triage", "Sort new issues by area and severity."),
            ("deploy-check", "Check a deploy before promoting it."),
            ("accessibility", "Audit a view for VoiceOver and keyboard access."),
            ("commit-message", "Write a Conventional Commits message."),
        ]
        claudeItems += skills.enumerated().map { index, skill in
            FootprintItem(tool: claude, kind: .skill, name: skill.0, summary: skill.1, path: "\(home)/.claude/skills/\(skill.0)/SKILL.md",
                          modified: ago(days: Double(index) * 2.5 + 1))
        }
        claudeItems += [
            FootprintItem(tool: claude, kind: .subagent, name: "reviewer", summary: "Reviews a diff before a pull request.", path: "\(home)/.claude/agents/reviewer.md", modified: ago(days: 14), size: 1_820),
        ]
        let codexConfig = "\(home)/.codex/config.toml"
        let codex = AgentTool(id: "codex", name: "Codex", home: "\(home)/.codex",
                              facts: [FootprintFact(label: "Model", value: "gpt-5.5")],
                              items: [
                                FootprintParser.mcpServer(name: "playwright", config: ["command": "npx", "args": ["@playwright/mcp@latest"]], tool: "codex", path: codexConfig, scope: nil, modified: ago(days: 4)),
                                FootprintItem(tool: "codex", kind: .skill, name: "release-notes", summary: "Write release notes from merged pull requests.",
                                              path: "\(home)/.codex/skills/release-notes/SKILL.md", modified: ago(days: 6)),
                                FootprintItem(tool: "codex", kind: .instructions, name: "AGENTS.md", summary: "22 lines", path: "\(home)/.codex/AGENTS.md", modified: ago(days: 10), size: 1_104),
                              ])
        let cursor = AgentTool(id: "cursor", name: "Grok Build", home: "\(home)/.cursor",
                               items: [
                                FootprintItem(tool: "cursor", kind: .rule, name: "house-style", summary: "Prefer small views and Swift Testing.", path: "\(home)/.cursor/rules/house-style.mdc", modified: ago(days: 21), size: 640),
                                FootprintItem(tool: "cursor", kind: .skill, name: "pr-body", summary: "Template and rules for the body of a pull request.", path: "\(home)/.cursor/skills/pr-body/SKILL.md", modified: ago(days: 8)),
                               ])
        return [
            AgentTool(id: claude, name: "Claude Code", home: "\(home)/.claude",
                      facts: [FootprintFact(label: "Model", value: "opus"), FootprintFact(label: "Permission Rules", value: "24"), FootprintFact(label: "Projects", value: "9")],
                      items: claudeItems),
            codex, cursor,
        ]
    }

    static var worktrees: [Worktree] {
        var agent = Worktree(path: "\(home)/Developer/shop/.claude/worktrees/agent-3f9c1a", repository: "\(home)/Developer/shop", branch: "worktree-agent-3f9c1a", head: "4be1c0d")
        agent.isClean = true
        agent.isMerged = true
        agent.lastCommit = ago(days: 3)
        var old = Worktree(path: "\(home)/Developer/smoothui.worktrees/fix-tooltip", repository: "\(home)/Developer/smoothui", branch: "fix/tooltip", head: "9a01f2e")
        old.isClean = true
        old.upstreamGone = true
        old.lastCommit = ago(days: 20)
        var dirty = Worktree(path: "\(home)/Developer/shop.worktrees/onboarding", repository: "\(home)/Developer/shop", branch: "feat/onboarding", head: "71c3aa9")
        dirty.isClean = false
        dirty.changedFiles = 4
        dirty.existsOnRemote = true
        dirty.lastCommit = ago(hours: 5)
        var active = Worktree(path: "\(home)/Developer/telltale.worktrees/feat-1.4", repository: "\(home)/Developer/telltale", branch: "feat/1.4", head: "c0ffee1")
        active.isClean = true
        active.existsOnRemote = true
        active.lastCommit = ago(days: 1)
        return [agent, old, dirty, active]
    }

    /// 1.8 GB across the two left-over worktrees.
    static var worktreeSizes: [String: Int64] {
        let trees = worktrees
        return [trees[0].path: 1_123_047, trees[1].path: 634_766, trees[2].path: 420_000, trees[3].path: 310_000]
    }

    static var shellFiles: [ShellFile] {
        let zshrc = """
        export PATH="$HOME/.local/bin:$PATH"
        export BUN_INSTALL="$HOME/.bun"
        export PATH="$BUN_INSTALL/bin:$PATH"
        export NVM_DIR="$HOME/.nvm"
        [ -s "$NVM_DIR/nvm.sh" ] && . "$NVM_DIR/nvm.sh"
        eval "$(mise activate zsh)"
        eval "$(zoxide init zsh)"
        alias claude-yolo="claude --dangerously-skip-permissions"
        export OPENAI_API_KEY="sk-example0000000000000000000000"
        export PNPM_HOME="$HOME/Library/pnpm"
        source ~/.zsh/aliases.zsh
        """
        let zprofile = """
        eval "$(/opt/homebrew/bin/brew shellenv)"
        export PATH="$HOME/.cargo/bin:$PATH"
        """
        return [
            ShellStartup.file(path: "\(home)/.zprofile", text: zprofile, modified: ago(days: 40)),
            ShellStartup.file(path: "\(home)/.zshrc", text: zshrc, modified: ago(days: 2)),
        ]
    }

    static var activity: [ActivityEvent] {
        let claude = SectionID.agentTool("claude-code")
        return [
            ActivityEvent(date: ago(hours: 1), change: .added, category: .hook, title: "Stop", detail: "Claude Code", target: claude),
            ActivityEvent(date: ago(hours: 3), change: .added, category: .worktree, title: "worktree-agent-3f9c1a", detail: "shop · ~/Developer/shop/.claude/worktrees/agent-3f9c1a", target: SectionID.worktrees),
            ActivityEvent(date: ago(days: 1, hours: 2), change: .changed, category: .shellFile, title: "~/.zshrc", target: SectionID.shell,
                          addedLines: ["alias claude-yolo=\"claude --dangerously-skip-permissions\"", "eval \"$(zoxide init zsh)\""],
                          removedLines: ["eval \"$(starship init zsh)\""]),
            ActivityEvent(date: ago(days: 1, hours: 6), change: .added, category: .mcpServer, title: "linear", detail: "Claude Code", target: claude),
            ActivityEvent(date: ago(days: 2), change: .scheduleChanged, category: .routine, title: "Download Invoices", detail: "com.example.download-invoices", target: "com.example.download-invoices"),
            ActivityEvent(date: ago(days: 2, hours: 4), change: .added, category: .skill, title: "release-notes", detail: "Codex", target: SectionID.agentTool("codex")),
            ActivityEvent(date: ago(days: 3), change: .removed, category: .worktree, title: "fix/navbar", detail: "smoothui · ~/Developer/smoothui.worktrees/fix-navbar"),
            ActivityEvent(date: ago(days: 4), change: .added, category: .cronJob, title: "check-inbox.sh", detail: "*/30 9-18 * * mon-fri", target: nil),
            ActivityEvent(date: ago(days: 4, hours: 5), change: .turnedOff, category: .routine, title: "Weekly Report", detail: "com.example.weekly-report", target: "com.example.weekly-report"),
            ActivityEvent(date: ago(days: 5), change: .added, category: .mcpServer, title: "postgres", detail: "Claude Code, shop", target: claude),
            ActivityEvent(date: ago(days: 6), change: .added, category: .plugin, title: "swift-lsp@claude-plugins-official", detail: "Claude Code", target: claude),
            ActivityEvent(date: ago(days: 6, hours: 3), change: .added, category: .loginItem, title: "Docker", detail: "Docker Desktop", target: SectionID.loginItems),
            ActivityEvent(date: ago(days: 7), change: .started, category: .watching, title: "Telltale"),
        ]
    }
}
#endif
