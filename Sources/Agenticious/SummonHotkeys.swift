import AppKit
import Combine

@MainActor
final class SummonHotkeys: ObservableObject {
    @Published private(set) var shortcuts: [SummonShortcut] = []
    @Published private(set) var problems: [UUID: String] = [:]
    @Published private(set) var loadError: String?
    var isRecording = false { didSet { if isRecording != oldValue { register() } } }

    private let center = HotkeyCenter()
    private let panel = SummonPanelController()
    private var plan = HotkeyPlan(shortcuts: [], presets: [], projects: [], agents: [])
    private var subscriptions: Set<AnyCancellable> = []
    private weak var store: SessionStore?

    func start(_ store: SessionStore) {
        guard self.store == nil else { return }
        self.store = store
        do { shortcuts = try store.presets.shortcutFile.load() }
        catch { loadError = "Could not load shortcuts. Your saved file has been preserved. \(error.localizedDescription)" }
        center.onPress = { [weak self] in self?.pressed($0) }
        Publishers.CombineLatest4($shortcuts, store.presets.$presets, store.$favorites, store.clients.$enabled)
            .sink { [weak self] shortcuts, presets, projects, agents in
                self?.plan = HotkeyPlan(shortcuts: shortcuts, presets: presets + [.chat], projects: projects, agents: agents)
                self?.register()
            }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)
            .sink { [weak self] _ in self?.center.unregisterAll() }.store(in: &subscriptions)
    }

    func problem(editing shortcut: SummonShortcut) -> String? {
        guard let store else { return nil }
        if let owner = plan.bindings.first(where: { $0.hotkey.matches(shortcut.hotkey) }), owner.id != shortcut.id {
            return shortcut.conflictMessage
        }
        return shortcut.hotkey.problem ?? shortcut.target.problem(presets: store.presets.allPresets,
                                                                projects: store.favorites, agents: store.clients.enabled)
            ?? shortcut.target.modelProblem
    }

    func save(_ shortcut: SummonShortcut) throws {
        if let problem = problem(editing: shortcut) { throw ConfigurationError(problem) }
        var updated = shortcuts
        if let index = updated.firstIndex(where: { $0.id == shortcut.id }) { updated[index] = shortcut }
        else { updated.append(shortcut) }
        try persist(updated)
    }

    func remove(_ shortcut: SummonShortcut) throws {
        try persist(shortcuts.filter { $0.id != shortcut.id })
    }

    private func persist(_ updated: [SummonShortcut]) throws {
        if let loadError { throw ConfigurationError(loadError) }
        guard let store else { throw ConfigurationError("Shortcuts are unavailable.") }
        try store.presets.shortcutFile.save(updated)
        shortcuts = updated
    }

    @discardableResult
    func show(presetID: String, in store: SessionStore) -> Bool {
        panel.show(SummonTarget(presetID: presetID), store: store)
    }

    var isPanelOpen: Bool { panel.isOpen }

    private func register() {
        var problems = plan.problems
        let refused = center.register(isRecording ? [] : plan.bindings.map(\.hotkey))
        for binding in plan.bindings where refused.contains(where: binding.hotkey.matches) {
            problems[binding.id] = "macOS wouldn't register \(binding.hotkey.display). Try another shortcut."
        }
        if problems != self.problems { self.problems = problems }
    }

    private func pressed(_ hotkey: Hotkey) {
        guard let store, let binding = plan.bindings.first(where: { $0.hotkey.matches(hotkey) }) else { return }
        panel.show(binding.target, store: store)
    }
}
