import SwiftUI

enum OnboardingStep: Int, CaseIterable {
    case welcome
    case agents
    case workspace
    case presets

    var title: String {
        switch self {
        case .welcome: "Welcome to Agenticious"
        case .agents: "Which coding agents do you use?"
        case .workspace: "Where should agents work?"
        case .presets: "Start from presets"
        }
    }

    var subtitle: String {
        switch self {
        case .welcome: "Run many coding agents side by side, and see at a glance which one needs you."
        case .agents: "Agenticious only offers, checks and tracks usage for the ones you pick."
        case .workspace: "Add the projects you work on. You can add more from the sidebar later."
        case .presets: "Keep the starter missions you want. Edit or add your own any time in Customize."
        }
    }
}

/// The first-launch guide: which coding agents to use, where they work, and what presets are.
struct OnboardingSheet: View {
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var clients: AgentClients
    @EnvironmentObject private var presets: TaskPresetStore
    @AppStorage("useWorktree") private var useWorktree = true
    @State private var step = OnboardingStep.welcome
    @State private var chosen: Set<AgentKind> = []
    @State private var choseAgents = false
    @State private var removedPresets: Set<String> = []
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(step.title).scaledFont(.system(size: 28, weight: .bold, design: .rounded))
                Text(step.subtitle).scaledFont(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28).padding(.vertical, 22)
            .background(AgenticiousStyle.panel)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch step {
                    case .welcome: welcome
                    case .agents: agents
                    case .workspace: workspace
                    case .presets: starterPresets
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
        .frame(width: 720, height: 620)
        .background(AgenticiousStyle.ink)
        .tint(AgenticiousStyle.lime)
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled()
        .task {
            chosen = clients.suggestion
            await clients.detect()
            if !choseAgents { chosen = clients.suggestion }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            point("rectangle.stack", "Summon agents", "Start Claude Code or Codex on a mission, each in its own worktree so they don't edit the same files.")
            point("hand.raised", "See who needs you", "Every agent shows its plan and status. Questions and permission requests come to the front.")
            point("square.stack", "Reuse your missions", "Presets turn the tasks you run often into one click or a keyboard shortcut.")
            Text("Takes under a minute. Everything here can be changed later in Preferences.")
                .scaledFont(.caption).foregroundStyle(AgenticiousStyle.violet)
        }
    }

    private var agents: some View {
        VStack(alignment: .leading, spacing: 16) {
            panel {
                ForEach(AgentKind.allCases) { agent in
                    AgentClientToggle(agent: agent, isOn: Binding { chosen.contains(agent) } set: { isOn in
                        choseAgents = true
                        if isOn { chosen.insert(agent) } else { chosen.remove(agent) }
                    })
                    if agent != AgentKind.allCases.last { Divider() }
                }
            }
            Text(chosen.isEmpty ? "Pick at least one agent to continue."
                 : "Found means your login shell can run the command. Pick an agent you'll install later too; the Providers page checks sign-in.")
                .scaledFont(.caption).foregroundStyle(chosen.isEmpty ? Color.orange : .secondary)
        }
    }

    private var workspace: some View {
        VStack(alignment: .leading, spacing: 16) {
            panel {
                if store.favorites.isEmpty {
                    Text("No projects yet. Agents can still run without one, for questions that don't belong to a codebase.")
                        .scaledFont(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(store.favorites) { project in
                        Label(project.name, systemImage: "folder").scaledFont(.callout)
                            .help(project.path ?? "")
                    }
                }
                Button("Add a project folder…", systemImage: "folder.badge.plus") {
                    if let url = FolderPicker.choose() { _ = store.addFavorite(url) }
                }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            }
            panel {
                Toggle("Give each new agent its own worktree", isOn: $useWorktree).toggleStyle(.switch)
                Text("In git projects, each agent works on its own branch in \(Worktrees.folder), so agents in the same repo don't edit the same files. You can change this for each mission.")
                    .scaledFont(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var starterPresets: some View {
        VStack(alignment: .leading, spacing: 16) {
            panel { PresetGuide() }
            panel {
                ForEach(presets.presets.filter { !$0.isCustom && !$0.isChat }) { preset in
                    Toggle(isOn: Binding { !removedPresets.contains(preset.id) } set: { keep in
                        if keep { removedPresets.remove(preset.id) } else { removedPresets.insert(preset.id) }
                    }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(preset.name, systemImage: preset.symbol).scaledFont(.callout.weight(.semibold))
                            if !preset.summary.isEmpty {
                                Text(preset.summary).scaledFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.switch)
                }
                Text("Custom task and Chat are always there.").scaledFont(.caption).foregroundStyle(.secondary)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle.fill").scaledFont(.callout).foregroundStyle(.orange)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                ForEach(OnboardingStep.allCases, id: \.self) { item in
                    Circle().fill(item == step ? AgenticiousStyle.lime : AgenticiousStyle.violet.opacity(0.35))
                        .frame(width: 7, height: 7)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Step \(step.rawValue + 1) of \(OnboardingStep.allCases.count)")
            Spacer()
            Button("Skip for now") { clients.completeOnboarding() }
                .buttonStyle(.borderless).foregroundStyle(.secondary)
            if let previous = OnboardingStep(rawValue: step.rawValue - 1) {
                Button("Back") { step = previous }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
            }
            if let next = OnboardingStep(rawValue: step.rawValue + 1) {
                Button("Continue", systemImage: "arrow.right") { step = next }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(AgenticiousButtonStyle())
                    .disabled(step == .agents && chosen.isEmpty)
            } else {
                Button("Start using Agenticious", systemImage: "checkmark", action: finish)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(AgenticiousButtonStyle())
            }
        }
        .padding(.horizontal, 28).padding(.vertical, 18)
        .background(AgenticiousStyle.panel)
    }

    private func finish() {
        clients.use(chosen)
        do {
            try presets.remove(ids: removedPresets)
            clients.completeOnboarding()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func point(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).scaledFont(.system(size: 18))
                .foregroundStyle(AgenticiousStyle.lime)
                .scaledFrame(width: 40, height: 40)
                .background(AgenticiousStyle.lime.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).scaledFont(.headline)
                Text(detail).scaledFont(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func panel(@ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) { content() }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }
}
