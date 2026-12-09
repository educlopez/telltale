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

    @ObservationIgnored private let launchctl = LaunchctlService()
    @ObservationIgnored private let plists = PlistStore()
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var previousRuns: [String: (runs: Int?, code: Int?)] = [:]
    @ObservationIgnored private let defaults = UserDefaults.standard
    /// Demo mode shows sample routines for screenshots and never touches launchd.
    @ObservationIgnored let isDemo = ProcessInfo.processInfo.arguments.contains("--demo")

    var notifyOnFailure: Bool {
        get { access(keyPath: \.notifyOnFailure); return defaults.object(forKey: "notifyOnFailure") as? Bool ?? true }
        set { withMutation(keyPath: \.notifyOnFailure) { defaults.set(newValue, forKey: "notifyOnFailure") } }
    }

    var showThirdParty: Bool {
        get { access(keyPath: \.showThirdParty); return defaults.bool(forKey: "showThirdParty") }
        set { withMutation(keyPath: \.showThirdParty) { defaults.set(newValue, forKey: "showThirdParty") } }
    }

    /// Sidebar selection for the Today overview, which is not a routine.
    static let todayID = "telltale.today"

    var isTodaySelected: Bool { selection == nil || selection == Self.todayID }

    var selectedItem: AgentItem? { items.first { $0.id == selection } }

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
            #if DEBUG
            if items.isEmpty { items = DemoData.items }
            #endif
            lastRefresh = .now
            if let selection, selection != Self.todayID, !items.contains(where: { $0.id == selection }) { self.selection = Self.todayID }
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

        let fresh = definitions.map { definition in
            AgentItem(
                definition: definition,
                status: statuses[definition.label] ?? .notLoaded,
                isDisabled: disabledSet.contains(definition.label),
                lastActivity: definition.logPaths.compactMap(LogReader.modificationDate).max()
            )
        }
        notifyNewFailures(in: fresh)
        if fresh != items { items = fresh }
        lastRefresh = .now
        if let selection, selection != Self.todayID, !items.contains(where: { $0.id == selection }) { self.selection = Self.todayID }
    }

    #if DEBUG
    /// Fixed data for snapshot tests and previews.
    func setPreviewItems(_ preview: [AgentItem]) { items = preview }
    #endif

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
