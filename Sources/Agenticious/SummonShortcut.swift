import Foundation

struct SummonTarget: Codable, Equatable {
    var project: Project?
    var presetID: String?
    var agent: AgentKind?
    var modelID = ""
    var effort = ""
    var useWorktree: Bool?

    @MainActor
    func preset(for project: Project, in presets: TaskPresetStore) -> TaskTemplate {
        presetID.map(presets.preset) ?? presets.lastPreset(for: project)
    }

    mutating func chooseAgent(_ choice: AgentKind?) {
        agent = choice
        chooseModel("")
    }

    mutating func chooseModel(_ id: String) {
        modelID = id
        effort = ""
    }

    func problem(presets: [TaskTemplate], projects: [Project], agents: [AgentKind]) -> String? {
        if let presetID, !presets.contains(where: { $0.id == presetID }) {
            return "This preset was removed. Choose another preset."
        }
        if let project, project != .none, !projects.contains(project) {
            return "This project was removed. Choose another project."
        }
        if let agent, !agents.contains(agent) {
            return "Enable \(agent.displayName) in Preferences or choose another agent."
        }
        return nil
    }
}

struct SummonShortcut: Codable, Identifiable, Equatable {
    var id = UUID()
    var hotkey: Hotkey
    var target: SummonTarget
}

struct ShortcutFile {
    let url: URL

    func load() throws -> [SummonShortcut] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let shortcuts = try JSONDecoder().decode([SummonShortcut].self, from: Data(contentsOf: url))
        guard Set(shortcuts.map(\.id)).count == shortcuts.count else {
            throw ConfigurationError("Shortcuts must have unique IDs.")
        }
        return shortcuts
    }

    func save(_ shortcuts: [SummonShortcut]) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(shortcuts).write(to: url, options: .atomic)
    }

    func importLegacyPresets(_ data: Data) throws {
        struct LegacyPreset: Decodable {
            let id: String
            let hotkey: Hotkey?
        }
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        let presets = try JSONDecoder().decode([LegacyPreset].self, from: data)
        let shortcuts = presets.compactMap { preset in
            preset.hotkey.map { SummonShortcut(hotkey: $0, target: SummonTarget(presetID: preset.id)) }
        }
        if !shortcuts.isEmpty { try save(shortcuts) }
    }
}

extension SummonTarget {
    var configurationSummary: String {
        var details = [String]()
        if let agent {
            details.append(agent.displayName)
            details.append(ModelCatalog.models(for: agent).first { $0.id == modelID }?.name ?? modelID)
            details.append(effort.isEmpty ? "Default effort" : ModelCatalog.effortName(effort))
        } else {
            details.append("Last agent, model and effort")
        }
        if let useWorktree { details.append(useWorktree ? "Own worktree" : "No worktree") }
        return details.joined(separator: " · ")
    }
}
