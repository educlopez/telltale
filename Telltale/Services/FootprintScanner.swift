import Foundation

/// Reads what coding agents set up in the home folder: MCP servers, hooks, plugins, skills, subagents,
/// commands, rules and instruction files. Read-only: it opens files and lists folders, and never writes,
/// runs an agent, or keeps a secret value.
nonisolated enum FootprintScanner {
    @concurrent
    static func scan(home: String = FileManager.default.homeDirectoryForCurrentUser.path) async -> [AgentTool] {
        let reader = Reader(home: home)
        let tools = [reader.claude(), reader.codex(), reader.cursor(), reader.gemini(), reader.opencode(), reader.grok(), reader.windsurf(), reader.shared()]
        return tools.compactMap(\.self)
    }

    struct Reader {
        let home: String
        private var fm: FileManager { .default }

        func path(_ relative: String) -> String { (home as NSString).appendingPathComponent(relative) }
        func exists(_ path: String) -> Bool { fm.fileExists(atPath: path) }

        func isDirectory(_ path: String) -> Bool {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
        }

        /// Folders macOS guards with a privacy prompt (Desktop, Documents, Downloads, iCloud Drive, cloud
        /// storage, other volumes). Opening a file there blocks until the user answers, so Telltale never
        /// reads a project's files from them on its own.
        func isProtected(_ path: String) -> Bool {
            let guarded = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Library/CloudStorage", "Pictures", "Movies", "Music"]
            return path.hasPrefix("/Volumes/") || guarded.contains { path == self.path($0) || path.hasPrefix(self.path($0) + "/") }
        }

        func json(_ path: String) -> [String: Any]? {
            guard let data = fm.contents(atPath: path) else { return nil }
            return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }

        func modified(_ path: String) -> Date? {
            (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        }

        func children(_ path: String) -> [String] {
            ((try? fm.contentsOfDirectory(atPath: path)) ?? []).filter { !$0.hasPrefix(".") }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }

        func app(_ names: [String]) -> String? {
            for name in names {
                for folder in ["/Applications", path("Applications")] {
                    let candidate = "\(folder)/\(name).app"
                    if exists(candidate) { return candidate }
                }
            }
            return nil
        }

        /// The size of a folder, summed from its files. Used for plugins, which are small.
        func folderSize(_ path: String) -> Int64? {
            guard let enumerator = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey]) else { return nil }
            var total: Int64 = 0
            var count = 0
            for case let url as URL in enumerator {
                count += 1
                if count > 20_000 { break }
                let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .isRegularFileKey])
                if values?.isRegularFile == true { total += Int64(values?.totalFileAllocatedSize ?? 0) }
            }
            return total
        }

        // MARK: Shared pieces

        /// Every `<folder>/<name>/SKILL.md`, with its description.
        func skills(in folder: String, tool: String, lock: [String: [FootprintFact]] = [:]) -> [FootprintItem] {
            children(folder).compactMap { name in
                let directory = (folder as NSString).appendingPathComponent(name)
                let file = (directory as NSString).appendingPathComponent("SKILL.md")
                guard let data = fm.contents(atPath: file) else { return nil }
                let front = Frontmatter.parse(String(decoding: data.prefix(16_384), as: UTF8.self))
                var facts: [FootprintFact] = []
                if let version = front["version"] { facts.append(FootprintFact(label: "Version", value: version)) }
                facts += lock[name] ?? []
                if let target = try? fm.destinationOfSymbolicLink(atPath: directory) {
                    facts.append(FootprintFact(label: "Linked To", value: (target as NSString).abbreviatingWithTildeInPath))
                }
                let description = front["description"].map { $0.count > 400 ? String($0.prefix(400)) + "…" : $0 } ?? ""
                return FootprintItem(tool: tool, kind: .skill, name: name, summary: description, facts: facts,
                                     path: file, modified: modified(file),
                                     fingerprint: "\(front["version"] ?? "")|\(StableHash.hex(String(decoding: data, as: UTF8.self)))")
            }
        }

        /// Markdown files in a folder (subagents, commands, rules), named after the file.
        func markdown(in folder: String, extensions: Set<String>, kind: FootprintKind, tool: String) -> [FootprintItem] {
            children(folder).compactMap { name in
                let file = (folder as NSString).appendingPathComponent(name)
                let ext = (name as NSString).pathExtension
                guard extensions.contains(ext), let data = fm.contents(atPath: file) else { return nil }
                let text = String(decoding: data.prefix(16_384), as: UTF8.self)
                let front = Frontmatter.parse(text)
                let summary = front["description"] ?? firstLine(text)
                return FootprintItem(tool: tool, kind: kind, name: (name as NSString).deletingPathExtension, summary: summary,
                                     path: file, modified: modified(file), size: Int64(data.count),
                                     fingerprint: StableHash.hex(String(decoding: data, as: UTF8.self)))
            }
        }

        func firstLine(_ text: String) -> String {
            var body = text
            if body.hasPrefix("---"), let end = body.range(of: "\n---", range: body.index(body.startIndex, offsetBy: 3)..<body.endIndex) {
                body = String(body[end.upperBound...])
            }
            let line = body.components(separatedBy: .newlines).first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
            return line.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespaces))
        }

        func instructions(_ file: String, tool: String, scope: String? = nil) -> FootprintItem? {
            guard let data = fm.contents(atPath: file) else { return nil }
            let lines = String(decoding: data, as: UTF8.self).components(separatedBy: .newlines).count
            return FootprintItem(tool: tool, kind: .instructions, name: (file as NSString).lastPathComponent,
                                 summary: "\(lines) lines", path: file, scope: scope, modified: modified(file), size: Int64(data.count),
                                 fingerprint: StableHash.hex(String(decoding: data, as: UTF8.self)))
        }

        // MARK: Claude Code

        func claude() -> AgentTool? {
            let folder = path(".claude"), config = path(".claude.json")
            guard isDirectory(folder) || exists(config) else { return nil }
            var tool = AgentTool(id: "claude-code", name: "Claude Code", home: folder, appPath: app(["Claude"]))
            var items: [FootprintItem] = []
            var projects: [String] = []
            if let root = json(config) {
                let date = modified(config)
                items += FootprintParser.mcpServers(root["mcpServers"] as? [String: Any] ?? [:], tool: tool.id, path: config, modified: date)
                if let all = root["projects"] as? [String: Any] {
                    projects = all.keys.sorted().filter { !isProtected($0) && isDirectory($0) }
                    for project in projects {
                        guard let servers = (all[project] as? [String: Any])?["mcpServers"] as? [String: Any] else { continue }
                        items += FootprintParser.mcpServers(servers, tool: tool.id, path: config, scope: project, modified: date)
                    }
                }
            }
            var permissionRules = 0
            var plugins: [String: Bool] = [:]
            var envNames: Set<String> = []
            for name in ["settings.json", "settings.local.json"] {
                let file = (folder as NSString).appendingPathComponent(name)
                guard let settings = json(file) else { continue }
                items += FootprintParser.hooks(settings, tool: tool.id, path: file, modified: modified(file))
                if let permissions = settings["permissions"] as? [String: Any] {
                    for key in ["allow", "deny", "ask"] { permissionRules += (permissions[key] as? [Any])?.count ?? 0 }
                }
                for (plugin, on) in (settings["enabledPlugins"] as? [String: Any]) ?? [:] { plugins[plugin] = (on as? Bool) ?? false }
                envNames.formUnion(((settings["env"] as? [String: Any]) ?? [:]).keys)
                if name == "settings.json", let model = settings["model"] as? String { tool.facts.append(FootprintFact(label: "Model", value: model)) }
            }
            // Project settings and MCP files, for the projects Claude Code knows about.
            for project in projects {
                for name in [".claude/settings.json", ".claude/settings.local.json"] {
                    let file = (project as NSString).appendingPathComponent(name)
                    guard let settings = json(file) else { continue }
                    items += FootprintParser.hooks(settings, tool: tool.id, path: file, scope: project, modified: modified(file))
                }
                let mcp = (project as NSString).appendingPathComponent(".mcp.json")
                if let root = json(mcp), let servers = root["mcpServers"] as? [String: Any] {
                    items += FootprintParser.mcpServers(servers, tool: tool.id, path: mcp, scope: project, modified: modified(mcp))
                }
                for name in ["CLAUDE.md", ".claude/CLAUDE.md"] {
                    if let item = instructions((project as NSString).appendingPathComponent(name), tool: tool.id, scope: project) { items.append(item) }
                }
            }
            let installed = (folder as NSString).appendingPathComponent("plugins/installed_plugins.json")
            if let root = json(installed) {
                items += FootprintParser.claudePlugins(root, enabled: plugins, path: installed).map { plugin in
                    var plugin = plugin
                    if isDirectory(plugin.path) {
                        plugin.size = folderSize(plugin.path)
                        let skills = children((plugin.path as NSString).appendingPathComponent("skills")).count
                        if skills > 0 { plugin.facts.append(FootprintFact(label: "Skills", value: "\(skills)")) }
                    }
                    return plugin
                }
            }
            items += skills(in: (folder as NSString).appendingPathComponent("skills"), tool: tool.id)
            items += markdown(in: (folder as NSString).appendingPathComponent("agents"), extensions: ["md"], kind: .subagent, tool: tool.id)
            items += markdown(in: (folder as NSString).appendingPathComponent("commands"), extensions: ["md"], kind: .command, tool: tool.id)
            if let item = instructions((folder as NSString).appendingPathComponent("CLAUDE.md"), tool: tool.id) { items.insert(item, at: 0) }
            if permissionRules > 0 { tool.facts.append(FootprintFact(label: "Permission Rules", value: "\(permissionRules)")) }
            if !envNames.isEmpty { tool.facts.append(FootprintFact(label: "Environment", value: envNames.count == 1 ? "1 variable" : "\(envNames.count) variables")) }
            if !projects.isEmpty { tool.facts.append(FootprintFact(label: "Projects", value: "\(projects.count)")) }
            tool.items = items
            return tool
        }

        // MARK: Codex

        func codex() -> AgentTool? {
            let folder = path(".codex")
            guard isDirectory(folder) else { return nil }
            var tool = AgentTool(id: "codex", name: "Codex", home: folder, appPath: app(["Codex", "ChatGPT"]))
            let config = (folder as NSString).appendingPathComponent("config.toml")
            if let data = fm.contents(atPath: config) {
                let parsed = FootprintParser.codexConfig(String(decoding: data, as: UTF8.self), path: config, modified: modified(config))
                tool.facts += parsed.facts
                tool.items += parsed.items
            }
            let hooks = (folder as NSString).appendingPathComponent("hooks.json")
            if let root = json(hooks) { tool.items += FootprintParser.hooks(root, tool: tool.id, path: hooks, modified: modified(hooks)) }
            tool.items += skills(in: (folder as NSString).appendingPathComponent("skills"), tool: tool.id)
            tool.items += markdown(in: (folder as NSString).appendingPathComponent("prompts"), extensions: ["md"], kind: .command, tool: tool.id)
            tool.items += markdown(in: (folder as NSString).appendingPathComponent("rules"), extensions: ["rules", "md"], kind: .rule, tool: tool.id)
            if let item = instructions((folder as NSString).appendingPathComponent("AGENTS.md"), tool: tool.id) { tool.items.insert(item, at: 0) }
            return tool
        }

        // MARK: Cursor

        func cursor() -> AgentTool? {
            let folder = path(".cursor")
            guard isDirectory(folder) else { return nil }
            var tool = AgentTool(id: "cursor", name: "Grok Build", home: folder, appPath: app(["Grok Build", "Cursor"]))
            let mcp = (folder as NSString).appendingPathComponent("mcp.json")
            if let root = json(mcp) { tool.items += FootprintParser.mcpServers(root["mcpServers"] as? [String: Any] ?? [:], tool: tool.id, path: mcp, modified: modified(mcp)) }
            let hooks = (folder as NSString).appendingPathComponent("hooks.json")
            if let root = json(hooks) { tool.items += FootprintParser.hooks(root, tool: tool.id, path: hooks, modified: modified(hooks)) }
            tool.items += skills(in: (folder as NSString).appendingPathComponent("skills"), tool: tool.id)
            tool.items += markdown(in: (folder as NSString).appendingPathComponent("rules"), extensions: ["mdc", "md"], kind: .rule, tool: tool.id)
            tool.items += markdown(in: (folder as NSString).appendingPathComponent("commands"), extensions: ["md"], kind: .command, tool: tool.id)
            return tool
        }

        // MARK: Gemini CLI

        func gemini() -> AgentTool? {
            let folder = path(".gemini")
            guard isDirectory(folder) else { return nil }
            var tool = AgentTool(id: "gemini", name: "Gemini CLI", home: folder)
            let settings = (folder as NSString).appendingPathComponent("settings.json")
            if let root = json(settings) {
                tool.items += FootprintParser.mcpServers(root["mcpServers"] as? [String: Any] ?? [:], tool: tool.id, path: settings, modified: modified(settings))
                tool.items += FootprintParser.hooks(root, tool: tool.id, path: settings, modified: modified(settings))
                if let model = (root["model"] as? [String: Any])?["name"] as? String ?? root["model"] as? String {
                    tool.facts.append(FootprintFact(label: "Model", value: model))
                }
            }
            let extensions = (folder as NSString).appendingPathComponent("extensions")
            tool.items += children(extensions).filter { isDirectory((extensions as NSString).appendingPathComponent($0)) }.map { name in
                let dir = (extensions as NSString).appendingPathComponent(name)
                return FootprintItem(tool: tool.id, kind: .plugin, name: name, summary: "Extension", path: dir, modified: modified(dir), size: folderSize(dir))
            }
            tool.items += skills(in: (folder as NSString).appendingPathComponent("skills"), tool: tool.id)
            if let item = instructions((folder as NSString).appendingPathComponent("GEMINI.md"), tool: tool.id) { tool.items.insert(item, at: 0) }
            return tool
        }

        // MARK: OpenCode

        func opencode() -> AgentTool? {
            let folder = path(".config/opencode")
            guard isDirectory(folder) else { return nil }
            var tool = AgentTool(id: "opencode", name: "OpenCode", home: folder)
            for name in ["opencode.json", "opencode.jsonc", "config.json"] {
                let file = (folder as NSString).appendingPathComponent(name)
                guard let root = json(file) else { continue }
                if let mcp = root["mcp"] as? [String: Any] {
                    // Some configs nest servers one level down under "servers".
                    var servers = mcp.filter { !($0.key == "servers") }
                    if let nested = mcp["servers"] as? [String: Any] { servers.merge(nested) { first, _ in first } }
                    tool.items += FootprintParser.mcpServers(servers, tool: tool.id, path: file, modified: modified(file))
                }
                if let model = root["model"] as? String { tool.facts.append(FootprintFact(label: "Model", value: model)) }
            }
            tool.items += skills(in: (folder as NSString).appendingPathComponent("skills"), tool: tool.id)
            tool.items += markdown(in: (folder as NSString).appendingPathComponent("agent"), extensions: ["md"], kind: .subagent, tool: tool.id)
            tool.items += markdown(in: (folder as NSString).appendingPathComponent("command"), extensions: ["md"], kind: .command, tool: tool.id)
            let plugins = (folder as NSString).appendingPathComponent("plugins")
            tool.items += children(plugins).map { name in
                let file = (plugins as NSString).appendingPathComponent(name)
                return FootprintItem(tool: tool.id, kind: .plugin, name: (name as NSString).deletingPathExtension, summary: "Plugin", path: file, modified: modified(file))
            }
            if let item = instructions((folder as NSString).appendingPathComponent("AGENTS.md"), tool: tool.id) { tool.items.insert(item, at: 0) }
            return tool
        }

        // MARK: Grok

        func grok() -> AgentTool? {
            let folder = path(".grok")
            guard isDirectory(folder) else { return nil }
            var tool = AgentTool(id: "grok", name: "Grok Build CLI", home: folder)
            let config = (folder as NSString).appendingPathComponent("config.toml")
            if let data = fm.contents(atPath: config) {
                let parsed = FootprintParser.codexConfig(String(decoding: data, as: UTF8.self), path: config, modified: modified(config), tool: tool.id)
                tool.facts += parsed.facts
                tool.items += parsed.items.filter { $0.kind == .mcpServer }
            }
            let plugins = (folder as NSString).appendingPathComponent("installed-plugins")
            tool.items += children(plugins).filter { isDirectory((plugins as NSString).appendingPathComponent($0)) }.map { name in
                let dir = (plugins as NSString).appendingPathComponent(name)
                return FootprintItem(tool: tool.id, kind: .plugin, name: name, summary: "Plugin", path: dir, modified: modified(dir))
            }
            tool.items += skills(in: (folder as NSString).appendingPathComponent("skills"), tool: tool.id)
            return tool
        }

        // MARK: Windsurf

        func windsurf() -> AgentTool? {
            let folder = path(".codeium/windsurf")
            guard isDirectory(folder) else { return nil }
            var tool = AgentTool(id: "windsurf", name: "Devin Desktop", home: folder, appPath: app(["Devin Desktop", "Windsurf"]))
            let mcp = (folder as NSString).appendingPathComponent("mcp_config.json")
            if let root = json(mcp) { tool.items += FootprintParser.mcpServers(root["mcpServers"] as? [String: Any] ?? [:], tool: tool.id, path: mcp, modified: modified(mcp)) }
            if let item = instructions((folder as NSString).appendingPathComponent("memories/global_rules.md"), tool: tool.id) { tool.items.append(item) }
            tool.items += skills(in: (folder as NSString).appendingPathComponent("skills"), tool: tool.id)
            return tool
        }

        // MARK: Shared skills (npx skills)

        func shared() -> AgentTool? {
            let folder = path(".agents")
            guard isDirectory(folder) else { return nil }
            var tool = AgentTool(id: "shared", name: "Shared Skills", home: folder)
            let lockFile = (folder as NSString).appendingPathComponent(".skill-lock.json")
            let lock = json(lockFile).map(FootprintParser.skillLock) ?? [:]
            tool.items += skills(in: (folder as NSString).appendingPathComponent("skills"), tool: tool.id, lock: lock)
            if let item = instructions((folder as NSString).appendingPathComponent("AGENTS.md"), tool: tool.id) { tool.items.insert(item, at: 0) }
            if !lock.isEmpty { tool.facts.append(FootprintFact(label: "Installed With npx skills", value: "\(lock.count)")) }
            guard !tool.items.isEmpty else { return nil }
            return tool
        }
    }
}
