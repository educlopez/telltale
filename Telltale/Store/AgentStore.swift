import Foundation
import Observation
import UserNotifications

@Observable
final class AgentStore {
    private(set) var items: [AgentItem] = []
    private(set) var isRefreshing = false
    private(set) var lastRefresh: Date?
    /// Remembered across launches, so the app reopens on the routine you were looking at.
    var selection: AgentItem.ID? = UserDefaults.standard.string(forKey: "selection") {
        didSet { UserDefaults.standard.set(selection, forKey: "selection") }
    }
    var errorMessage: String?
    /// Labels with an action in flight, so their controls can show progress.
    private(set) var busy: Set<String> = []
    /// Recorded runs per label, oldest first.
    private(set) var history: [String: [RunRecord]] = [:]
    private(set) var cronJobs: [CronJob] = []
    private(set) var systemRoutines: [SystemRoutine] = []
    /// Nil until the user asks to see them.
    private(set) var backgroundItems: [BackgroundItem]?
    private(set) var backgroundItemsError: String?
    private(set) var isLoadingBackgroundItems = false
    /// Shows the New Routine sheet.
    var isCreatingRoutine = false
    /// The routine waiting for the user to confirm Delete Routine.
    var pendingDeletion: AgentItem?

    @ObservationIgnored private let launchctl = LaunchctlService()
    @ObservationIgnored let plists: PlistStore
    @ObservationIgnored private let historyStore: HistoryStore
    /// Where new routines write their output and errors.
    @ObservationIgnored let logDirectory: URL
    @ObservationIgnored private var previousStatus: [String: RuntimeStatus] = [:]
    @ObservationIgnored private var startedAt: [String: Date] = [:]
    @ObservationIgnored private var historyLoaded = false
    @ObservationIgnored private var lastBackfill: Date?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var previousRuns: [String: (runs: Int?, code: Int?)] = [:]
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Demo mode shows sample routines for screenshots and never touches launchd.
    @ObservationIgnored let isDemo: Bool

    init(
        plists: PlistStore = PlistStore(),
        history: HistoryStore = HistoryStore(),
        logDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs/Telltale"),
        isDemo: Bool = ProcessInfo.processInfo.arguments.contains("--demo")
    ) {
        self.plists = plists
        self.historyStore = history
        self.logDirectory = logDirectory
        self.isDemo = isDemo
    }

    var notifyOnFailure: Bool {
        get { access(keyPath: \.notifyOnFailure); return defaults.object(forKey: "notifyOnFailure") as? Bool ?? true }
        set { withMutation(keyPath: \.notifyOnFailure) { defaults.set(newValue, forKey: "notifyOnFailure") } }
    }

    var showThirdParty: Bool {
        get { access(keyPath: \.showThirdParty); return defaults.bool(forKey: "showThirdParty") }
        set { withMutation(keyPath: \.showThirdParty) { defaults.set(newValue, forKey: "showThirdParty") } }
    }

    /// Shows `/Library/LaunchAgents` and `/Library/LaunchDaemons`, read-only.
    var showSystem: Bool {
        get { access(keyPath: \.showSystem); return defaults.bool(forKey: "showSystem") }
        set {
            withMutation(keyPath: \.showSystem) { defaults.set(newValue, forKey: "showSystem") }
            if !newValue { systemRoutines = [] }
            Task { await refresh() }
        }
    }


    /// Sidebar selection for the Today overview, which is not a routine.
    static let todayID = "telltale.today"
    static let loginItemsID = "telltale.login-items"

    var isTodaySelected: Bool { selection == nil || selection == Self.todayID }

    var selectedItem: AgentItem? { items.first { $0.id == selection } }
    var selectedCronJob: CronJob? { cronJobs.first { $0.id == selection } }
    var selectedSystemRoutine: SystemRoutine? { systemRoutines.first { $0.id == selection } }

    /// Labels a new routine cannot use: every loaded routine and every plist in the folder.
    var takenLabels: Set<String> {
        var labels = Set(items.map(\.id))
        if !isDemo {
            let files = (try? FileManager.default.contentsOfDirectory(atPath: plists.directory.path)) ?? []
            labels.formUnion(files.filter { $0.hasSuffix(".plist") }.map { String($0.dropLast(6)) })
        }
        return labels
    }

    func history(for item: AgentItem) -> [RunRecord] { history[item.id] ?? [] }

    func cronJobs(matching query: String) -> [CronJob] {
        cronJobs.filter { query.isEmpty || $0.command.localizedCaseInsensitiveContains(query) }
    }

    func systemRoutines(matching query: String) -> [SystemRoutine] {
        systemRoutines.filter {
            query.isEmpty || $0.definition.label.localizedCaseInsensitiveContains(query) || $0.definition.displayName.localizedCaseInsensitiveContains(query)
        }
    }

    private var selectionExists: Bool {
        guard let selection, selection != Self.todayID, selection != Self.loginItemsID else { return true }
        return items.contains { $0.id == selection } || cronJobs.contains { $0.id == selection } || systemRoutines.contains { $0.id == selection }
    }

    var visibleItems: [AgentItem] {
        showThirdParty ? items : items.filter { $0.definition.origin == .script }
    }

    var myItems: [AgentItem] { items.filter { $0.definition.origin == .script } }

    var attentionCount: Int { myItems.filter(\.health.needsAttention).count }

    func groups(matching query: String) -> [(origin: AgentOrigin, items: [AgentItem])] {
        let filtered = visibleItems.filter {
            query.isEmpty || $0.definition.label.localizedCaseInsensitiveContains(query) || $0.definition.displayName.localizedCaseInsensitiveContains(query)
        }
        return AgentOrigin.allCases.compactMap { origin in
            let matches = filtered.filter { $0.definition.origin == origin }
            return matches.isEmpty ? nil : (origin, matches)
        }
    }

    func startPolling(every interval: Duration = .seconds(30)) {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: interval)
            }
        }
    }

    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        if isDemo {
            // Sample data only: demo mode never reads the real crontab, login items or system folders.
            #if DEBUG
            if items.isEmpty {
                items = DemoData.items
                history = DemoData.history
                cronJobs = DemoData.cronJobs
            }
            systemRoutines = showSystem ? DemoData.systemRoutines : []
            #endif
            lastRefresh = .now
            if !selectionExists { selection = Self.todayID }
            return
        }

        let definitions = plists.loadAll()
        let launchctl = launchctl
        async let disabled = launchctl.disabledLabels()
        let statuses = await withTaskGroup(of: (String, RuntimeStatus).self) { group in
            for definition in definitions {
                group.addTask { (definition.label, await launchctl.status(of: definition.label)) }
            }
            var result: [String: RuntimeStatus] = [:]
            for await (label, status) in group { result[label] = status }
            return result
        }
        let disabledSet = await disabled
        async let cron = CronReader.read()
        let wantsSystem = showSystem
        async let system = wantsSystem ? SystemRoutine.loadAll(launchctl: launchctl) : []

        let fresh = definitions.map { definition in
            AgentItem(
                definition: definition,
                status: statuses[definition.label] ?? .notLoaded,
                isDisabled: disabledSet.contains(definition.label),
                lastActivity: definition.logPaths.compactMap(LogReader.modificationDate).max()
            )
        }
        notifyNewFailures(in: fresh)
        await recordRuns(in: fresh)
        if fresh != items { items = fresh }
        let freshCron = await cron
        if freshCron != cronJobs { cronJobs = freshCron }
        let freshSystem = await system
        if freshSystem != systemRoutines { systemRoutines = freshSystem }
        lastRefresh = .now
        if !selectionExists { selection = Self.todayID }
        backfillHistoryIfDue()
    }

    #if DEBUG
    /// Fixed data for snapshot tests and previews.
    func setPreviewItems(_ preview: [AgentItem]) { items = preview }
    func setPreviewHistory(_ preview: [String: [RunRecord]]) { history = preview }
    #endif

    // MARK: History

    /// Compares each routine with the last poll and records the runs that finished in between.
    private func recordRuns(in fresh: [AgentItem]) async {
        if !historyLoaded {
            historyLoaded = true
            let loaded = await historyStore.loadAll(fresh.map(\.id))
            history.merge(loaded) { _, disk in disk }
        }
        let now = Date.now
        var incoming: [String: [RunRecord]] = [:]
        for item in fresh {
            defer { previousStatus[item.id] = item.status }
            guard let previous = previousStatus[item.id] else { continue }
            if item.status.isRunning && !previous.isRunning { startedAt[item.id] = now }
            if let record = RunHistory.transition(from: previous, to: item.status, startedAt: startedAt[item.id], now: now) {
                incoming[item.id] = [record]
                startedAt[item.id] = nil
            }
        }
        await saveHistory(incoming)
    }

    private func saveHistory(_ incoming: [String: [RunRecord]]) async {
        guard !incoming.isEmpty else { return }
        do {
            let updated = try await historyStore.add(incoming)
            history.merge(updated) { _, new in new }
        } catch {
            // History is a convenience: keep the runs in memory when the disk write fails.
            for (label, records) in incoming { history[label] = RunHistory.merge(history[label] ?? [], records) }
        }
    }

    /// Reads launchd's exit lines from the unified log every 15 minutes, off the main actor,
    /// to fill in runs that happened while Telltale was not open.
    private func backfillHistoryIfDue() {
        guard !isDemo, lastBackfill.map({ Date.now.timeIntervalSince($0) > 15 * 60 }) ?? true else { return }
        let since = max(lastBackfill ?? .distantPast, Date.now.addingTimeInterval(-3 * 86400))
        lastBackfill = .now
        let labels = Set(items.map(\.id))
        Task {
            let found = await SystemLogHistory.fetch(since: since.addingTimeInterval(-60), labels: labels)
            await saveHistory(found)
        }
    }

    // MARK: Login items

    /// Reads login and background items. Only after the user asks, never at launch.
    func loadBackgroundItems() async {
        if isDemo {
            #if DEBUG
            backgroundItems = DemoData.backgroundItems
            #endif
            return
        }
        isLoadingBackgroundItems = true
        defer { isLoadingBackgroundItems = false }
        do {
            backgroundItems = try await BackgroundItemReader.read()
            backgroundItemsError = nil
        } catch {
            backgroundItemsError = error.localizedDescription
        }
    }

    // MARK: Actions

    func runNow(_ item: AgentItem) async {
        await perform(item) { try await $0.runNow(item.definition.label) }
    }

    func stop(_ item: AgentItem) async {
        await perform(item) { try await $0.stop(item.definition.label) }
    }

    func setEnabled(_ enabled: Bool, _ item: AgentItem) async {
        await perform(item) { enabled ? try await $0.enable(item.definition) : try await $0.disable(item.definition) }
    }

    func saveSchedule(_ triggers: Triggers, for item: AgentItem) async {
        await perform(item) { [plists] launchctl in
            try plists.save(triggers, for: item.definition)
            if !item.isDisabled { try await launchctl.reload(item.definition) }
        }
    }

    /// Writes the plist into the user's LaunchAgents folder and loads it. Returns false when it could not.
    @discardableResult
    func createRoutine(_ draft: RoutineDraft) async -> Bool {
        if isDemo {
            #if DEBUG
            items.append(DemoData.item(for: draft, logDirectory: logDirectory))
            items.sort { $0.definition.displayName.localizedStandardCompare($1.definition.displayName) == .orderedAscending }
            selection = draft.label
            #endif
            return true
        }
        busy.insert(draft.label)
        defer { busy.remove(draft.label) }
        do {
            let url = try plists.create(draft, logDirectory: logDirectory)
            try await launchctl.bootstrap(url)
        } catch {
            errorMessage = error.localizedDescription
            await refresh()
            return false
        }
        try? await Task.sleep(for: .milliseconds(400))
        await refresh()
        selection = draft.label
        return true
    }

    /// Only the user's own routines, in their own LaunchAgents folder.
    func canDelete(_ item: AgentItem) -> Bool {
        item.definition.origin == .script && (isDemo || plists.owns(item.definition))
    }

    /// Unloads the routine and moves its plist to the Trash. Its script and logs stay where they are.
    func deleteRoutine(_ item: AgentItem) async {
        guard canDelete(item) else { return }
        if isDemo {
            items.removeAll { $0.id == item.id }
            selection = Self.todayID
            return
        }
        busy.insert(item.id)
        defer { busy.remove(item.id) }
        do {
            try await launchctl.remove(item.definition.label)
            try plists.moveToTrash(item.definition)
            selection = Self.todayID
        } catch {
            errorMessage = error.localizedDescription
        }
        await refresh()
    }

    private func perform(_ item: AgentItem, _ action: (LaunchctlService) async throws -> Void) async {
        guard !isDemo else { return }
        busy.insert(item.id)
        defer { busy.remove(item.id) }
        do {
            try await action(launchctl)
        } catch {
            errorMessage = error.localizedDescription
        }
        // Give launchd a moment so the new state shows right away.
        try? await Task.sleep(for: .milliseconds(400))
        await refresh()
    }

    // MARK: Notifications

    func requestNotificationPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    /// Notifies once per new failed run of the user's own routines.
    private func notifyNewFailures(in fresh: [AgentItem]) {
        defer {
            previousRuns = Dictionary(uniqueKeysWithValues: fresh.map { ($0.id, ($0.status.runs, $0.status.lastExitCode)) })
        }
        guard notifyOnFailure, !previousRuns.isEmpty else { return }
        for item in fresh where item.definition.origin == .script {
            guard let code = item.status.lastExitCode, code != 0, let previous = previousRuns[item.id] else { continue }
            let ranAgain = (item.status.runs ?? 0) > (previous.runs ?? 0)
            guard ranAgain || previous.code != code else { continue }
            let content = UNMutableNotificationContent()
            content.title = "\(item.definition.displayName) failed"
            content.body = ExitCodeExplanation.explain(code)
            content.userInfo = ["label": item.id]
            let request = UNNotificationRequest(identifier: "\(item.id)-\(item.status.runs ?? 0)", content: content, trigger: nil)
            UNUserNotificationCenter.current().add(request)
        }
    }
}
