import Foundation
import Testing
@testable import Telltale

/// Parsers for agent configs, with fixture text. Secret values in fixtures are fake.
@Suite("Agent footprint")
struct FootprintTests {
    private func json(_ text: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    @Test func claudeGlobalAndProjectMCPServers() throws {
        let root = try json("""
        {
          "mcpServers": {
            "github": { "type": "http", "url": "https://api.example.com/mcp?api_key=FAKEFAKEFAKE123456", "headers": { "Authorization": "Bearer FAKE-TOKEN-123456789" } },
            "engram": { "type": "stdio", "command": "engram", "args": ["mcp"], "env": { "ENGRAM_TOKEN": "fake-secret-value-123" } }
          },
          "projects": {
            "/Users/jane/shop": { "mcpServers": { "postgres": { "command": "npx", "args": ["-y", "server-postgres", "--password", "hunter2"] } } }
          }
        }
        """)
        let global = FootprintParser.mcpServers(root["mcpServers"] as! [String: Any], tool: "claude-code", path: "/Users/jane/.claude.json")
        #expect(global.map(\.name) == ["engram", "github"])
        let github = try #require(global.last)
        #expect(github.facts.contains(FootprintFact(label: "Transport", value: "http")))
        #expect(github.facts.contains(FootprintFact(label: "Headers", value: "Authorization: ••••")))
        #expect(github.summary == "https://api.example.com/mcp?api_key=••••")
        let engram = try #require(global.first)
        #expect(engram.summary == "engram mcp")
        #expect(engram.facts.contains(FootprintFact(label: "Environment", value: "ENGRAM_TOKEN=••••")))

        let project = try #require((root["projects"] as? [String: Any])?["/Users/jane/shop"] as? [String: Any])
        let servers = FootprintParser.mcpServers(project["mcpServers"] as! [String: Any], tool: "claude-code", path: "x", scope: "/Users/jane/shop")
        let postgres = try #require(servers.first)
        #expect(postgres.scope == "/Users/jane/shop")
        #expect(postgres.summary == "npx -y server-postgres --password ••••")
        #expect(postgres.facts.first == FootprintFact(label: "Transport", value: "stdio"))

        // No secret value anywhere in what the app keeps.
        for item in global + servers {
            let everything = ([item.summary, item.fingerprint] + item.facts.map(\.value)).joined()
            for secret in ["FAKEFAKEFAKE123456", "FAKE-TOKEN-123456789", "fake-secret-value-123", "hunter2"] {
                #expect(!everything.contains(secret))
            }
        }
    }

    @Test func claudeAndCodexHooks() throws {
        let root = try json("""
        {
          "hooks": {
            "PreToolUse": [
              { "matcher": "Bash", "hooks": [ { "type": "command", "command": "rtk hook claude" } ] },
              { "matcher": "*", "hooks": [ { "type": "command", "command": "API_TOKEN=fake-value-abc notify-hook" } ] }
            ],
            "SessionStart": [ { "hooks": [ { "type": "command", "command": "engram session-start" } ] } ]
          },
          "permissions": { "allow": ["Bash(ls)"] }
        }
        """)
        let hooks = FootprintParser.hooks(root, tool: "claude-code", path: "/s.json")
        #expect(hooks.count == 3)
        #expect(hooks.map(\.name) == ["PreToolUse (Bash) #1", "PreToolUse (*) #2", "SessionStart"])
        #expect(hooks[0].summary == "rtk hook claude")
        #expect(hooks[1].summary == "API_TOKEN=•••• notify-hook")
        #expect(hooks[0].facts.contains(FootprintFact(label: "Event", value: "PreToolUse")))
        #expect(hooks[0].facts.contains(FootprintFact(label: "Matcher", value: "Bash")))
    }

    @Test func cursorHooksAndMCP() throws {
        let hooksRoot = try json("""
        { "version": 1, "hooks": { "stop": [ { "command": "./hooks/done.sh", "timeout": 10 } ], "preToolUse": [ { "command": "guard.sh", "matcher": "Shell" } ] } }
        """)
        let hooks = FootprintParser.hooks(hooksRoot, tool: "cursor", path: "/h.json")
        #expect(hooks.map(\.name) == ["preToolUse (Shell)", "stop"])
        #expect(hooks[1].summary == "./hooks/done.sh")

        let mcp = try json("""
        { "mcpServers": { "posthog": { "url": "https://mcp.posthog.com/sse" }, "icons": { "command": "npx", "args": ["icons-mcp"], "env": { "ICONS_KEY": "x" } } } }
        """)
        let servers = FootprintParser.mcpServers(mcp["mcpServers"] as! [String: Any], tool: "cursor", path: "/m.json")
        #expect(servers.map(\.name) == ["icons", "posthog"])
        #expect(servers[1].facts.first == FootprintFact(label: "Transport", value: "sse"))
        #expect(servers[0].facts.contains(FootprintFact(label: "Environment", value: "ICONS_KEY=••••")))
    }

    @Test func geminiSettingsAndOpenCodeCommandArray() throws {
        let gemini = try json("""
        { "mcpServers": { "fs": { "command": "npx", "args": ["@mcp/fs", "/Users/jane"], "disabled": true }, "remote": { "httpUrl": "https://mcp.example.com/mcp" } } }
        """)
        let servers = FootprintParser.mcpServers(gemini["mcpServers"] as! [String: Any], tool: "gemini", path: "/g.json")
        #expect(servers[0].name == "fs" && !servers[0].isEnabled)
        #expect(servers[1].summary == "https://mcp.example.com/mcp")

        let opencode = try json("""
        { "mcp": { "engram": { "type": "local", "command": ["engram", "mcp", "--tools=agent"], "enabled": true } } }
        """)
        let local = FootprintParser.mcpServers(opencode["mcp"] as! [String: Any], tool: "opencode", path: "/o.json")
        #expect(local.first?.summary == "engram mcp --tools=agent")
        #expect(local.first?.facts.first == FootprintFact(label: "Transport", value: "local"))
    }

    @Test func codexTOMLServersPluginsAndModel() {
        let toml = """
        model = "gpt-5.5" # the default
        approval_policy = "on-request"

        [projects."/Users/jane/Developer/shop"]
        trust_level = "trusted"

        [mcp_servers.posthog]
        url = "https://mcp.posthog.com/mcp"
        enabled = false

        [mcp_servers.codegraph]
        command = "codegraph"
        args = [
          "serve",
          "--mcp", # inline comment
        ]

        [mcp_servers.codegraph.tools.codegraph_explore]
        approval_mode = "approve"

        [mcp_servers.linear]
        command = "npx"
        args = ["-y", "linear-mcp"]
        env = { LINEAR_API_KEY = "lin_api_FAKEFAKEFAKEFAKE" }

        [mcp_servers.node_repl]
        command = 'node'
        [mcp_servers.node_repl.env]
        NODE_OPTIONS = "--max-old-space-size=4096"

        [plugins."caveman@caveman"]
        enabled = true

        [plugins."figma@claude-plugins-official"]
        enabled = false

        [[skills.config]]
        enabled = true

        [desktop]
        note = \"\"\"
        a [multi-line]
        string = with equals
        \"\"\"
        """
        let parsed = FootprintParser.codexConfig(toml, path: "/c.toml", modified: nil)
        #expect(parsed.facts == [FootprintFact(label: "Model", value: "gpt-5.5")])
        let servers = parsed.items.filter { $0.kind == .mcpServer }
        #expect(servers.map(\.name) == ["codegraph", "linear", "node_repl", "posthog"])
        #expect(servers[0].summary == "codegraph serve --mcp")
        #expect(servers[1].facts.contains(FootprintFact(label: "Environment", value: "LINEAR_API_KEY=••••")))
        #expect(servers[2].facts.contains(FootprintFact(label: "Environment", value: "NODE_OPTIONS=••••")))
        #expect(servers[3].isEnabled == false)
        let plugins = parsed.items.filter { $0.kind == .plugin }
        #expect(plugins.map(\.name) == ["caveman@caveman", "figma@claude-plugins-official"])
        #expect(plugins.map(\.isEnabled) == [true, false])
        let everything = parsed.items.flatMap { [$0.summary, $0.fingerprint] + $0.facts.map(\.value) }.joined()
        #expect(!everything.contains("FAKEFAKE"))
    }

    @Test func tomlValues() {
        let tables = TOMLParser.parse("""
        a = 1_000
        b = true
        c = "x # not a comment"
        d = { name = "n", list = [1, 2] }
        "quoted.key" = 'lit'
        [t]
        e.f = "dotted"
        """)
        #expect(tables[[]]?["a"] == .number(1000))
        #expect(tables[[]]?["b"] == .bool(true))
        #expect(tables[[]]?["c"] == .string("x # not a comment"))
        #expect(tables[[]]?["d"] == .table(["name": .string("n"), "list": .array([.number(1), .number(2)])]))
        #expect(tables[[]]?["quoted.key"] == .string("lit"))
        #expect(tables[["t", "e"]]?["f"] == .string("dotted"))
    }

    @Test func skillFrontmatter() {
        let folded = Frontmatter.parse("""
        ---
        name: pr-body
        description: >-
          Template and rules for the body of a pull request:
          what changed and why.

        version: "1.2.0"
        metadata:
          author: jane
        ---
        # PR body
        """)
        #expect(folded["name"] == "pr-body")
        #expect(folded["description"] == "Template and rules for the body of a pull request: what changed and why.")
        #expect(folded["version"] == "1.2.0")
        #expect(folded["author"] == nil)

        let literal = Frontmatter.parse("---\nname: x\ndescription: |\n  line one\n  line two\n---\n")
        #expect(literal["description"] == "line one\nline two")
        let quoted = Frontmatter.parse("---\ndescription: 'It''s quoted'\n---")
        #expect(quoted["description"] == "It's quoted")
        #expect(Frontmatter.parse("# No frontmatter").isEmpty)
    }

    @Test func skillLock() throws {
        let root = try json("""
        { "version": 3, "skills": { "pr-body": { "source": "educlopez/skills", "sourceType": "github", "skillFolderHash": "64867f7097b9a075", "updatedAt": "2026-11-06T16:32:29.635Z" } } }
        """)
        let lock = FootprintParser.skillLock(root)
        #expect(lock["pr-body"] == [
            FootprintFact(label: "Source", value: "educlopez/skills"),
            FootprintFact(label: "Revision", value: "64867f7"),
            FootprintFact(label: "Updated", value: "2026-11-06"),
        ])
    }

    @Test func claudePluginsWithEnabledState() throws {
        let root = try json("""
        { "version": 2, "plugins": {
          "context-mode@context-mode": [ { "scope": "user", "installPath": "/p/cm", "version": "2.2.11", "installedAt": "2026-03-24T16:22:23.340Z", "lastUpdated": "2026-12-09T15:03:17.569Z" } ],
          "old@market": [ { "scope": "user", "installPath": "/p/old", "version": "0.1.0" } ]
        } }
        """)
        let plugins = FootprintParser.claudePlugins(root, enabled: ["context-mode@context-mode": true], path: "/i.json")
        #expect(plugins.map(\.name) == ["context-mode@context-mode", "old@market"])
        #expect(plugins[0].isEnabled && !plugins[1].isEnabled)
        #expect(plugins[0].summary == "Version 2.2.11 · On")
        #expect(plugins[0].modified != nil)
        #expect(plugins[0].path == "/p/cm")
    }

    @Test func neverOpensFilesBehindAPrivacyPrompt() {
        let reader = FootprintScanner.Reader(home: "/Users/jane")
        #expect(reader.isProtected("/Users/jane/Documents/New project"))
        #expect(reader.isProtected("/Users/jane/Library/Mobile Documents/com~apple~CloudDocs/x"))
        #expect(reader.isProtected("/Volumes/External/repo"))
        #expect(!reader.isProtected("/Users/jane/Developer/shop"))
        #expect(!reader.isProtected("/Users/jane/DocumentsArchive"))
    }

    @Test func scannerReadsAFakeHome() async throws {
        let home = FileManager.default.temporaryDirectory.appending(path: "telltale-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        func write(_ relative: String, _ text: String) throws {
            let url = home.appending(path: relative)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
        }
        try write(".claude.json", #"{"mcpServers": {"a": {"command": "a"}}, "projects": {}}"#)
        try write(".claude/settings.json", #"{"hooks": {"Stop": [{"hooks": [{"type": "command", "command": "say done"}]}]}, "permissions": {"allow": ["x", "y"]}, "env": {"SECRET_THING": "x"}}"#)
        try write(".claude/skills/one/SKILL.md", "---\nname: one\ndescription: The first skill.\n---\n")
        try write(".claude/agents/reviewer.md", "---\ndescription: Reviews diffs.\n---\nBody")
        try write(".codex/config.toml", "model = \"m\"\n[mcp_servers.x]\ncommand = \"x\"\n")
        try write(".agents/skills/shared-one/SKILL.md", "---\nname: shared-one\ndescription: >-\n  Shared.\n---\n")
        try write(".agents/.skill-lock.json", #"{"skills": {"shared-one": {"source": "jane/skills"}}}"#)

        let tools = await FootprintScanner.scan(home: home.path)
        #expect(tools.map(\.id) == ["claude-code", "codex", "shared"])
        let claude = try #require(tools.first)
        #expect(claude.items(.mcpServer).count == 1)
        #expect(claude.items(.hook).map(\.summary) == ["say done"])
        #expect(claude.items(.skill).first?.summary == "The first skill.")
        #expect(claude.items(.subagent).first?.summary == "Reviews diffs.")
        #expect(claude.facts.contains(FootprintFact(label: "Permission Rules", value: "2")))
        #expect(claude.facts.contains(FootprintFact(label: "Environment", value: "1 variable")))
        #expect(tools[1].facts == [FootprintFact(label: "Model", value: "m")])
        #expect(tools[2].items(.skill).first?.facts.contains(FootprintFact(label: "Source", value: "jane/skills")) == true)
    }
}

@Suite("Redaction")
struct RedactionTests {
    @Test func secretNames() {
        #expect(Redaction.isSecretName("OPENAI_API_KEY"))
        #expect(Redaction.isSecretName("GITHUB_TOKEN"))
        #expect(Redaction.isSecretName("db-password"))
        #expect(!Redaction.isSecretName("PATH"))
        #expect(!Redaction.isSecretName("KEYBOARD_LAYOUT"))
        #expect(!Redaction.isSecretName("NVM_DIR"))
    }

    @Test func commands() {
        #expect(Redaction.redactCommand("export OPENAI_API_KEY=\"\(Fixture.apiKey)\"") == "export OPENAI_API_KEY=••••")
        #expect(Redaction.redactCommand("curl -H 'Authorization: Bearer \(Fixture.bearer)'") == "curl -H 'Authorization: Bearer ••••'")
        #expect(Redaction.redactCommand("tool --api-key=\(Fixture.cliKey) run") == "tool --api-key=•••• run")
        #expect(Redaction.redactCommand("export PATH=\"$HOME/.bun/bin:$PATH\"") == "export PATH=\"$HOME/.bun/bin:$PATH\"")
        #expect(Redaction.redactCommand("echo \(Fixture.githubToken)") == "echo ••••")
        #expect(Redaction.redactURL("https://user:pw@example.com/x?token=abc&page=2") == "https://user:••••@example.com/x?token=••••&page=2")
    }
}


/// Secret-shaped values built at run time, so secret scanners do not flag the source.
private enum Fixture {
    static let apiKey = ["sk", String(repeating: "x", count: 18)].joined(separator: "-")
    static let cliKey = String(repeating: "w", count: 6)
    static let bearer = String(repeating: "y", count: 17)
    static let githubToken = ["ghp", String(repeating: "z", count: 20)].joined(separator: "_")
}