import Foundation
import Testing
@testable import Telltale

/// A small process tree: Terminal → login → zsh → Claude Code, which started a Vite server, a watch job
/// and agent-browser's Chrome; plus an orphaned Next server, Spotify, a root daemon and Telltale itself.
private let psFixture = """
    1     0     0 14-05:00:00   0.0 /sbin/launchd
  100     1   501 14-04:00:00   0.1 /System/Applications/Utilities/Terminal.app/Contents/MacOS/Terminal
  101   100     0 14-04:00:00   0.0 login -pf jane
  102   101   501 14-04:00:00   0.0 -zsh
  200   102   501    02:00:00   5.0 claude --resume
  201   200   501    01:59:00   0.0 /bin/zsh -c npm run dev
  202   201   501    01:58:00   0.3 node /Users/jane/shop/node_modules/.bin/vite
  300   200   501    01:30:00   0.0 /bin/zsh -c npm run watch
  301   300   501    01:30:00   2.0 npm run watch
  302   301   501    01:29:00   1.0 node /Users/jane/tokens/node_modules/.bin/chokidar
  400   200   501    02:10:00   1.0 node /Users/jane/.npm/_npx/1a2b/node_modules/agent-browser/bin/daemon.js
  401   400   501    02:00:00  10.0 /Users/jane/.agent-browser/browsers/chrome-mac/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing --headless=new --user-data-dir=/tmp/x
  402   401   501    02:00:00   4,5 /Users/jane/.agent-browser/browsers/chrome-mac/Google Chrome for Testing.app/Contents/Frameworks/Google Chrome for Testing Framework.framework/Versions/1/Helpers/Google Chrome for Testing Helper (Renderer).app/Contents/MacOS/Google Chrome for Testing Helper (Renderer) --type=renderer --headless=new
  403   401   501    02:00:00   0.5 /Users/jane/.agent-browser/browsers/chrome-mac/Google Chrome for Testing.app/Contents/Frameworks/Google Chrome for Testing Framework.framework/Versions/1/Helpers/Google Chrome for Testing Helper (GPU).app/Contents/MacOS/Google Chrome for Testing Helper (GPU) --type=gpu-process
  500     1   501 6-18:00:00   0.0 /Users/jane/.nvm/versions/node/v26/bin/node /Users/jane/blog/node_modules/next/dist/server/next-server.js
  600     1   501 14-00:00:00   0.3 /Applications/Spotify.app/Contents/MacOS/Spotify
  700     1     0 14-00:00:00   0.0 /usr/sbin/cupsd -l
  800   102   501       00:10   0.0 python3 -m http.server 8000
  900     1   501  1-00:00:00   0.0 /Users/jane/Applications/Telltale.app/Contents/MacOS/Telltale
  901   900   501    03:00:00   0.0 /bin/sleep 3600
 1000   102   501    03:00:00   0.0 vim notes.md
 1100     1   501 14-00:00:00   2.0 /Applications/Google Chrome.app/Contents/MacOS/Google Chrome
 1101  1100   501 14-00:00:00   1.0 /Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer) --type=renderer
 1200     1   501    02:00:00   0.0 /Users/jane/.nvm/versions/node/v26/bin/node /Users/jane/x/watch.js
 1300     1   502    05:00:00   0.0 /Users/bob/.nvm/versions/node/v26/bin/node /Users/bob/server.js
 1400     1   501 3-00:00:00   0.0 /Users/jane/.nvm/versions/node/v26/bin/node /Users/jane/blog/node_modules/next/dist/telemetry/detached-flush.js dev /Users/jane/blog
 1500     1   501 2-00:00:00   0.0 node /Users/jane/.codegraph/lib/dist/bin/codegraph.js serve --mcp --path /Users/jane/shop
 1510   200   501    01:00:00   0.0 node /Users/jane/.npm/_npx/9/node_modules/@modelcontextprotocol/server-filesystem/dist/index.js
 1600     1   501    03:00:00   0.0 /bin/zsh -c rg foo | head -5
 1601  1600   501    03:00:00   0.0 rg foo
 1602  1600   501    03:00:00   0.0 head -5
  310   200   501    02:00:00   0.0 /bin/zsh -c rg bar | head -3
  311   310   501    02:00:00   0.0 head -3
garbage line
"""

private let lsofFixture = """
p202
cnode
f20
n127.0.0.1:5173
f21
n[::1]:5173
p500
cnode
f18
n127.0.0.1:3000
p600
cSpotify
f80
n127.0.0.1:7768
p800
cPython
f3
n*:8000
p200
cclaude
f9
n127.0.0.1:41000
p1300
cnode
f4
n*:9000
p1400
cnode
f5
n127.0.0.1:25000
"""

private let pmsetFixture = """
2026-12-09 16:28:13 +0100
Assertion status system-wide:
   PreventUserIdleDisplaySleep    1
Listed by owning process:
   pid 55430(caffeinate): [0x0012404d00019f72] 07:10:08 PreventUserIdleSystemSleep named: "caffeinate command-line tool"
\tDetails: caffeinate asserting forever
   pid 402(Google Chrome for Testing Helper (Renderer)): [0x0012404d00059f73] 02:00:00 PreventUserIdleDisplaySleep named: "Capturing"
   pid 99039(Claude): [0x0011c0fe00018a63] 16:13:19 NoIdleSleepAssertion named: "Electron"
"""

private func builder(routines: [Int32: String] = [:], displaySleep: Set<Int32> = [402]) -> RunningNowBuilder {
    RunningNowBuilder(
        tree: ProcessTree(ProcessTable.parse(psFixture)), listeners: ListeningPorts.parse(lsofFixture),
        displaySleepPIDs: displaySleep, routines: routines, currentUID: 501, ownPID: 900, longJobThreshold: 3600,
        directory: { "/Users/jane/project-\($0)" }, startTime: { Int($0) * 10 }
    )
}

@Suite("Running Now parsing")
struct RunningNowParsingTests {
    @Test func parsesPsLines() throws {
        let records = ProcessTable.parse(psFixture)
        #expect(records.count == 33)
        let renderer = try #require(records.first { $0.pid == 402 })
        #expect(renderer.cpu == 4.5)
        #expect(renderer.name == "Google Chrome for Testing Helper (Renderer)")
        let shell = try #require(records.first { $0.pid == 102 })
        #expect(shell.name == "zsh")
        let next = try #require(records.first { $0.pid == 500 })
        #expect(next.elapsed == 583_200)
        #expect(next.shortCommand == "node /Users/jane/blog/node_modules/next/dist/server/next-server.js")
    }

    @Test func parsesElapsedTime() {
        let expected: TimeInterval = 1_227_579 // 14 days, 4:59:39
        #expect(ProcessTable.parseElapsed("14-04:59:39") == expected)
        #expect(ProcessTable.parseElapsed("12:42") == 762)
        #expect(ProcessTable.parseElapsed("01:02:03") == 3723)
        #expect(ProcessTable.parseElapsed("soon") == nil)
    }

    @Test func parsesLsofListeners() {
        let ports = ListeningPorts.parse(lsofFixture)
        #expect(ports[202] == [5173])
        #expect(ports[500] == [3000])
        #expect(ports[800] == [8000])
        #expect(ports.count == 7)
    }

    @Test func parsesDisplaySleepAssertions() {
        let all = PowerAssertions.parse(pmsetFixture)
        #expect(all[55430] == ["PreventUserIdleSystemSleep"])
        #expect(all[402] == ["PreventUserIdleDisplaySleep"])
        #expect(PowerAssertions.displaySleepPIDs(pmsetFixture) == [402])
    }

    @Test func buildsTreeBothWays() {
        let tree = ProcessTree(ProcessTable.parse(psFixture))
        #expect(tree.ancestors(of: 202).map(\.pid) == [201, 200, 102, 101, 100])
        #expect(Set(tree.descendants(of: 401).map(\.pid)) == [402, 403])
        #expect(Set(tree.descendants(of: 200).map(\.pid)) == [201, 202, 300, 301, 302, 310, 311, 400, 401, 402, 403, 1510])
    }
}

@Suite("Running Now classification")
struct RunningNowClassificationTests {
    private let tree = ProcessTree(ProcessTable.parse(psFixture))

    @Test func attributesToTheFirstRecognizableAncestor() {
        // node → zsh → claude: Claude Code, not the terminal further up.
        #expect(Starter.attribute(202, in: tree, routines: [:]) == .claudeCode)
        #expect(Starter.attribute(800, in: tree, routines: [:]) == .terminal("Terminal"))
        #expect(Starter.attribute(500, in: tree, routines: [:]) == .unknown)
        #expect(Starter.attribute(500, in: tree, routines: [500: "Blog"]) == .routine("Blog"))
        #expect(Starter.attribute(202, in: tree, routines: [201: "Shop"]) == .routine("Shop"))
    }

    @Test func recognizesAgentsAndTerminals() {
        func record(_ args: String) -> ProcessRecord { ProcessRecord(pid: 2, ppid: 1, uid: 501, elapsed: 0, cpu: 0, args: args) }
        #expect(Starter.recognize(record("/opt/homebrew/bin/codex exec")) == .codex)
        #expect(Starter.recognize(record("node /usr/local/lib/node_modules/@google/gemini-cli/dist/index.js")) == .gemini)
        #expect(Starter.recognize(record("/Applications/Ghostty.app/Contents/MacOS/ghostty")) == .terminal("Ghostty"))
        #expect(Starter.recognize(record("/Applications/iTerm.app/Contents/MacOS/iTerm2")) == .terminal("iTerm2"))
        #expect(Starter.recognize(record("/Applications/WezTerm.app/Contents/MacOS/wezterm-gui")) == .terminal("WezTerm"))
        #expect(Starter.recognize(record("/bin/zsh")) == nil)
    }

    @Test func classifiesServerKinds() {
        func kind(_ args: String) -> ServerKind { ServerKind.classify(ProcessRecord(pid: 2, ppid: 1, uid: 501, elapsed: 0, cpu: 0, args: args)) }
        #expect(kind("node /Users/jane/shop/node_modules/.bin/vite") == .vite)
        #expect(kind("node /Users/jane/blog/node_modules/next/dist/bin/next dev") == .next)
        #expect(kind("node server.js") == .node)
        #expect(kind("python3 -m http.server 8000") == .pythonHTTP)
        #expect(kind("/opt/homebrew/bin/python3.13 manage.py runserver") == .python)
        #expect(kind("puma 6.4.0 (tcp://localhost:3000) [shop]") == .rails)
        #expect(kind("ruby bin/rails server") == .rails)
        #expect(kind("php -S localhost:8080") == .php)
        #expect(kind("/opt/homebrew/opt/postgresql@17/bin/postgres -D /opt/homebrew/var/postgresql@17") == .postgres)
        #expect(kind("/opt/homebrew/opt/redis/bin/redis-server 127.0.0.1:6379") == .redis)
        #expect(kind("/Applications/Docker.app/Contents/MacOS/com.docker.backend") == .docker)
        #expect(kind("/usr/local/bin/caddy run") == .other)
    }

    @Test func detectsHeadlessBrowsersFromArguments() {
        func record(_ args: String) -> ProcessRecord { ProcessRecord(pid: 2, ppid: 1, uid: 501, elapsed: 0, cpu: 0, args: args) }
        let headless = record("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless --screenshot")
        let normal = record("/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
        let playwright = record("/Users/jane/Library/Caches/ms-playwright/chromium-1254/chrome-mac/Chromium.app/Contents/MacOS/Chromium --remote-debugging-pipe")
        let shell = record("/Users/jane/Library/Caches/ms-playwright/chromium_headless_shell-1254/chrome-mac/headless_shell --headless")
        let puppeteer = record("/Users/jane/.cache/puppeteer/chrome/mac_arm-131/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing --headless=new")
        let notBrowser = record("node script.js --headless")
        #expect(HeadlessDetection.isAutomated(headless))
        #expect(!HeadlessDetection.isAutomated(normal))
        #expect(HeadlessDetection.isAutomated(playwright))
        #expect(HeadlessDetection.isAutomated(shell))
        #expect(HeadlessDetection.isAutomated(puppeteer))
        #expect(!HeadlessDetection.isAutomated(notBrowser))
        #expect(BrowserTool.detect(headless, ancestors: []) == .chrome)
        #expect(BrowserTool.detect(playwright, ancestors: []) == .playwright)
        #expect(BrowserTool.detect(shell, ancestors: []) == .playwright)
        #expect(BrowserTool.detect(puppeteer, ancestors: []) == .puppeteer)
        #expect(BrowserTool.detect(headless, ancestors: [record("node /x/node_modules/playwright-core/cli.js")]) == .playwright)
    }
}

@Suite("Running Now list")
struct RunningNowBuilderTests {
    @Test func listsTheUsersServersOnly() throws {
        let snapshot = builder().build()
        // Spotify (an app's own port), claude (an agent), Telltale and another user's server are left out.
        #expect(snapshot.servers.map(\.pid) == [500, 202, 800])
        let vite = try #require(snapshot.servers.first { $0.pid == 202 })
        #expect(vite.kind == .vite)
        #expect(vite.ports == [5173])
        #expect(vite.starter == .claudeCode)
        #expect(vite.directory == "/Users/jane/project-202")
        #expect(vite.id == "202-2020")
        #expect(vite.canStop)
        #expect(snapshot.servers.first { $0.pid == 500 }?.kind == .next)
        #expect(snapshot.servers.first { $0.pid == 800 }?.kind == .pythonHTTP)
        #expect(snapshot.servers.first { $0.pid == 800 }?.starter == .terminal("Terminal"))
    }

    @Test func groupsBrowserHelpersUnderTheTopProcess() throws {
        let snapshot = builder().build()
        #expect(snapshot.browsers.count == 1)
        let browser = try #require(snapshot.browsers.first)
        #expect(browser.pid == 401)
        #expect(browser.tool == .agentBrowser)
        #expect(browser.helperCount == 2)
        #expect(browser.cpu == 15)
        #expect(browser.holdsDisplaySleep)
        #expect(browser.needsWarning)
        #expect(browser.starter == .claudeCode)
        #expect(snapshot.warnings.map(\.pid) == [401])
    }

    @Test func browserWarningNeedsAgeOrAssertion() throws {
        let snapshot = builder(displaySleep: []).build()
        let browser = try #require(snapshot.browsers.first)
        #expect(!browser.holdsDisplaySleep)
        #expect(browser.needsWarning) // up two hours
    }

    @Test func listsTopmostLongJobsFromTerminalsAndAgents() {
        let snapshot = builder().build()
        // npm run watch (not its node child, not the zsh -c around it); the orphaned node script;
        // not vim, not Telltale's own child, not the Vite server's npm, not the agent-browser daemon.
        // Plus the stuck pipe whose shell lost its session (rg and head under the orphaned zsh).
        #expect(Set(snapshot.jobs.map(\.pid)) == [301, 1200, 1601, 1602])
        #expect(snapshot.jobs.first { $0.pid == 301 }?.command == "npm run watch")
        #expect(snapshot.jobs.first { $0.pid == 301 }?.starter == .claudeCode)
        #expect(snapshot.jobs.first { $0.pid == 1200 }?.starter == .unknown)
        #expect(snapshot.summary == "3 servers · 1 headless browser · 4 long jobs")
    }

    @Test func pipesAttachedToALiveAgentAreNotJobs() {
        // head -3 under Claude Code's live shell: the agent is still waiting on it.
        let snapshot = builder().build()
        #expect(!snapshot.all.contains { $0.pid == 311 })
        let stuck = snapshot.jobs.filter { [1601, 1602].contains($0.pid) }
        #expect(stuck.count == 2)
        let allLeftBehind = stuck.allSatisfy { $0.isLeftBehind }
        #expect(allLeftBehind)
    }

    @Test func marksWhatASessionLeftBehindAndSortsItFirst() {
        let snapshot = builder().build()
        // The orphaned Next server and node script; not what live sessions run.
        #expect(snapshot.servers.first { $0.pid == 500 }?.isLeftBehind == true)
        #expect(snapshot.servers.first { $0.pid == 202 }?.isLeftBehind == false)
        #expect(snapshot.servers.first { $0.pid == 800 }?.isLeftBehind == false)
        #expect(snapshot.jobs.first { $0.pid == 1200 }?.isLeftBehind == true)
        #expect(snapshot.jobs.first { $0.pid == 301 }?.isLeftBehind == false)
        #expect(snapshot.browsers.first?.isLeftBehind == false)
        #expect(snapshot.jobs.last?.pid == 301)
        #expect(snapshot.leftBehindCount == 4)
        // Left behind (500, 1200, 1601, 1602) plus the flagged browser; not every process.
        #expect(snapshot.attentionCount == 5)
        #expect(snapshot.headline == "4 left behind · 3 servers · 1 headless browser · 4 long jobs")
    }

    @Test func routineAncestorIsNotLeftBehind() {
        let snapshot = builder(routines: [500: "Blog"]).build()
        #expect(snapshot.servers.first { $0.pid == 500 }?.isLeftBehind == false)
        #expect(snapshot.servers.first { $0.pid == 500 }?.starter == .routine("Blog"))
    }

    @Test func helpersGoToOtherProcesses() throws {
        let snapshot = builder().build()
        // The Next telemetry flusher listening on 25000 and the orphaned codegraph MCP server;
        // not the MCP server a live Claude Code session is using.
        #expect(snapshot.others.map(\.pid) == [1400, 1500])
        #expect(!snapshot.servers.contains { $0.pid == 1400 })
        let telemetry = try #require(snapshot.others.first)
        #expect(telemetry.helperRole == .telemetry)
        #expect(telemetry.ports == [25000])
        #expect(telemetry.isLeftBehind)
        #expect(snapshot.others.last?.helperRole == .mcpServer)
        #expect(!snapshot.all.contains { $0.pid == 1510 })
        #expect(snapshot.count == 8)
    }

    @Test func detectsHelperRoles() {
        func role(_ args: String) -> HelperRole? { HelperRole.detect(ProcessRecord(pid: 2, ppid: 1, uid: 501, elapsed: 0, cpu: 0, args: args)) }
        #expect(role("node /x/node_modules/next/dist/telemetry/detached-flush.js dev /x") == .telemetry)
        #expect(role("node codegraph.js serve --mcp --path /x") == .mcpServer)
        #expect(role("npx -y @modelcontextprotocol/server-github") == .mcpServer)
        #expect(role("node /Users/jane/mcp/linear-mcp/dist/index.js") == .mcpServer)
        #expect(role("node /x/typescript/lib/tsserver.js") == .languageServer)
        #expect(role("/Users/jane/go/bin/gopls serve") == .languageServer)
        #expect(role("node /Users/jane/.vscode/extensions/ms-python/out/server.js") == .editorHelper)
        #expect(role("adb -L tcp:5037 fork-server server --reply-fd 4") == .toolDaemon)
        #expect(role("node node_modules/.bin/vite") == nil)
        #expect(role("npm run watch") == nil)
    }

    @Test func groupsProcessesThatShareAFolder() {
        func item(_ pid: Int32, _ folder: String?, leftBehind: Bool = false) -> RunningItem {
            var item = RunningItem(category: .server, pid: pid, startTime: 0, name: "node", command: "node \(pid)", executable: "node",
                                   directory: folder, elapsed: 60, cpu: 1, starter: .claudeCode, canStop: pid != 3)
            item.ports = [3000 + Int(pid)]
            item.isLeftBehind = leftBehind
            return item
        }
        let entries = RunningEntry.entries([item(1, "/a", leftBehind: true), item(2, "/b"), item(3, "/a"), item(4, nil), item(5, nil)])
        #expect(entries.map(\.id) == ["group:/a", "2-0", "4-0", "5-0"])
        guard case .group(let group) = entries.first else { Issue.record("expected a group"); return }
        #expect(group.name == "a")
        #expect(group.items.map(\.pid) == [1, 3])
        #expect(group.ports == [3001, 3003])
        #expect(group.leftBehindCount == 1)
        #expect(group.stoppable.map(\.pid) == [1])
    }

    @Test func hideKeySurvivesNewPortsAndPids() {
        func item(_ pid: Int32, port: Int, folder: String) -> RunningItem {
            var item = RunningItem(category: .server, pid: pid, startTime: Int(pid), name: "Python", command: "Python -m http.server \(port)",
                                   executable: "Python", directory: folder, elapsed: 1, cpu: 0, starter: .unknown, canStop: true)
            item.kind = .pythonHTTP
            return item
        }
        #expect(item(10, port: 8000, folder: "/a").hideKey == item(99, port: 8123, folder: "/a").hideKey)
        #expect(item(10, port: 8000, folder: "/a").hideKey != item(10, port: 8000, folder: "/b").hideKey)
    }

    @Test func leavesOutAnAppsBundledRuntime() throws {
        let ps = """
            1     0     0 1-00:00:00   0.0 /sbin/launchd
           50     1   501    05:00:00   0.0 /Applications/Raycast.app/Contents/Resources/node/bin/node --title=Raycast
           55     1   501    05:00:00   0.0 /Applications/Raycast.app/Contents/MacOS/Raycast
           60    55   501    05:00:00   0.0 node /Users/jane/Library/Application Support/com.raycast.macos/backend.js
        """
        // Raycast's backend runs a node it keeps in Application Support; `ps` shows its renamed title.
        var records = ProcessTable.parse(ps)
        let backend = try #require(records.firstIndex { $0.pid == 60 })
        records[backend].executable = "/Users/jane/Library/Application Support/com.raycast.macos/node/bin/node"
        // A server started in an editor's terminal: app → zsh → python. It stays.
        records.append(ProcessRecord(pid: 70, ppid: 55, uid: 501, elapsed: 60, cpu: 0, args: "/bin/zsh"))
        records.append(ProcessRecord(pid: 71, ppid: 70, uid: 501, elapsed: 60, cpu: 0, args: "python3 -m http.server 8000"))
        let builder = RunningNowBuilder(
            tree: ProcessTree(records), listeners: [50: [7265], 60: [7266], 71: [8000]], displaySleepPIDs: [], routines: [:],
            currentUID: 501, ownPID: 900, longJobThreshold: 3600, directory: { _ in nil }, startTime: { _ in 0 }
        )
        let snapshot = builder.build()
        #expect(snapshot.servers.map(\.pid) == [71])
        #expect(snapshot.others.isEmpty)
    }

    @Test func routineProcessesAreNotLongJobs() {
        let snapshot = builder(routines: [1200: "Watcher"]).build()
        #expect(!snapshot.jobs.contains { $0.pid == 1200 })
    }
}

@Suite("Running Now safety")
struct ProcessGuardTests {
    private let tree = ProcessTree(ProcessTable.parse(psFixture))
    private func can(_ pid: Int32, ownPID: Int32 = 900, ancestors: Set<Int32> = []) throws -> Bool {
        ProcessGuard.canSignal(try #require(tree[pid]), currentUID: 501, ownPID: ownPID, ownAncestors: ancestors)
    }

    @Test func allowsTheUsersOwnProcesses() throws {
        #expect(try can(202))
        #expect(try can(401))
        #expect(try can(301))
    }

    @Test func neverActsOnRootOtherUsersOrSystem() throws {
        #expect(try !can(700)) // root
        #expect(try !can(101)) // root login
        #expect(try !can(1300)) // another user
        #expect(try !can(100)) // /System, and a terminal
        #expect(try !can(1))
    }

    @Test func neverActsOnTelltaleOrItsParents() throws {
        #expect(try !can(900)) // itself
        #expect(try !can(202, ownPID: 999, ancestors: [202, 201]))
        #expect(try !can(200)) // Claude Code itself
        let snapshot = builder().build()
        #expect(!snapshot.all.contains { $0.pid == 900 })
    }

    @Test func confirmationNamesProcessPortAndFolder() throws {
        let vite = try #require(builder().build().servers.first { $0.pid == 202 })
        let text = RunningNowView.confirmation(for: vite)
        #expect(text.contains("node (process 202)"))
        #expect(text.contains(":5173"))
        #expect(text.contains("project-202"))
    }
}
