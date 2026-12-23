import SwiftUI

struct TaskCardFields: OptionSet, Hashable {
    let rawValue: Int

    static let agent = Self(rawValue: 1 << 0)
    static let model = Self(rawValue: 1 << 1)
    static let status = Self(rawValue: 1 << 2)
    static let preset = Self(rawValue: 1 << 3)
    static let progress = Self(rawValue: 1 << 4)
    static let stepCount = Self(rawValue: 1 << 5)
    static let steps = Self(rawValue: 1 << 6)
    static let branch = Self(rawValue: 1 << 7)
    static let worktree = Self(rawValue: 1 << 8)
    static let elapsed = Self(rawValue: 1 << 9)
    static let actions = Self(rawValue: 1 << 10)
    static let startup = Self(rawValue: 1 << 11)
    /// Only read with `.agent`: the agent's name as text instead of its badge.
    static let agentAsText = Self(rawValue: 1 << 12)
    /// Off by default: the footer already counts the commands to review.
    static let cleanup = Self(rawValue: 1 << 13)

    enum AgentStyle: CaseIterable {
        case badge, text, hidden

        var title: String {
            switch self {
            case .badge: "Badge with logo"
            case .text: "Plain text"
            case .hidden: "Hidden"
            }
        }
    }

    var agentStyle: AgentStyle {
        get { !contains(.agent) ? .hidden : contains(.agentAsText) ? .text : .badge }
        set {
            self[.agent] = newValue != .hidden
            self[.agentAsText] = newValue == .text
        }
    }

    /// What a card shows in place of the badge: the agent's name when it is text, then the model.
    func agentText(agent: AgentKind, model: String?) -> String? {
        let parts = [agentStyle == .text ? agent.displayName : nil, model].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    subscript(field: Self) -> Bool {
        get { contains(field) }
        set {
            if newValue { insert(field) } else { remove(field) }
        }
    }
}

struct TaskCardPreferences: DynamicProperty {
    enum Location: String {
        case sidebar, home
    }

    @AppStorage var isCompact: Bool
    @AppStorage private var regular: TaskCardFields
    @AppStorage private var compact: TaskCardFields

    init(_ location: Location, defaults: UserDefaults = .standard) {
        let key = "taskCards.\(location.rawValue)"
        var fields: TaskCardFields = [.agent, .model, .status, .preset, .progress, .stepCount, .startup]
        switch location {
        case .sidebar:
            fields.insert(.actions)
            if defaults.object(forKey: "sidebarShowBranches") as? Bool != false { fields.insert(.branch) }
        case .home:
            fields.formUnion([.steps, .branch, .elapsed])
        }
        _isCompact = AppStorage(wrappedValue: false, key + ".isCompact", store: defaults)
        _regular = AppStorage(wrappedValue: fields, key + ".regular", store: defaults)
        _compact = AppStorage(wrappedValue: [.progress], key + ".compact", store: defaults)
    }

    var fields: TaskCardFields { isCompact ? compact : regular }
    var selection: Binding<TaskCardFields> { isCompact ? $compact : $regular }
}
