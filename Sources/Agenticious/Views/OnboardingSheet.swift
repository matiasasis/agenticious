import SwiftUI

enum OnboardingStep: Int, CaseIterable {
    case welcome
    case agents
    case workspace
    case presets

    var title: String {
        switch self {
        case .welcome: "Welcome to Agenticious"
        case .agents: "Which AI coding assistants do you use?"
        case .workspace: "What will agents work on?"
        case .presets: "Pick your starter presets"
        }
    }

    var subtitle: String {
        switch self {
        case .welcome: "Hand tasks to AI coding agents, let several work at once, and see at a glance which one needs you."
        case .agents: "Claude Code (from Anthropic) and Codex (from OpenAI) are the assistants that do the work. Pick the ones you have an account for."
        case .workspace: "Add the folders agents should work in, such as a code project. You can add more from the sidebar later."
        case .presets: "Presets are ready-made instructions for common jobs. Hide the ones you won't use. You can show them again in Settings → Task presets."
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
    @State private var hiddenPresetIDs: Set<String> = []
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
            hiddenPresetIDs = presets.hiddenPresetIDs
            chosen = clients.suggestion
            await clients.detect()
            if !choseAgents { chosen = clients.suggestion }
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            point("wand.and.stars", "Summon agents", "Describe a task in your own words and an agent starts on it. Several can work at the same time without getting in each other's way.")
            point("hand.raised", "See who needs you", "Each agent shows its plan and progress. When one has a question or needs your OK, it moves to the top.")
            point("square.stack", "Reuse what works", "Presets save the instructions for jobs you do often, so starting one takes a click or a keyboard shortcut.")
            Text("Takes about a minute. You can change all of this later in Settings.")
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
                 : "Agenticious checked which ones are installed on this Mac. You can also pick one you'll install later.")
                .scaledFont(.caption).foregroundStyle(chosen.isEmpty ? Color.orange : .secondary)
        }
    }

    private var workspace: some View {
        VStack(alignment: .leading, spacing: 16) {
            panel {
                if store.favorites.isEmpty {
                    Text("No folders yet. You can also start agents without one, to ask questions or research something.")
                        .scaledFont(.callout).foregroundStyle(.secondary)
                } else {
                    ForEach(store.favorites) { project in
                        Label(project.name, systemImage: "folder").scaledFont(.callout)
                            .help(project.path ?? "")
                    }
                }
                Button("Add a folder…", systemImage: "folder.badge.plus") {
                    if let url = FolderPicker.choose() { _ = store.addFavorite(url) }
                }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            }
            panel {
                Toggle("Give each new agent its own worktree (recommended)", isOn: $useWorktree).toggleStyle(.switch)
                Text("A worktree is a private copy of your project for one agent, so agents working at the same time don't overwrite each other's changes. It applies to projects that use Git, and you can turn it off for a single task when you start it.")
                    .scaledFont(.caption).foregroundStyle(.secondary)
            }
            panel { WorkspaceTrustToggle().toggleStyle(.switch) }
        }
    }

    private var starterPresets: some View {
        VStack(alignment: .leading, spacing: 16) {
            panel { PresetGuide() }
            panel {
                ForEach(presets.presets.filter { !$0.isCustom }) { preset in
                    Toggle(isOn: Binding { !hiddenPresetIDs.contains(preset.id) } set: { show in
                        if show { hiddenPresetIDs.remove(preset.id) } else { hiddenPresetIDs.insert(preset.id) }
                    }) {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(preset.name, systemImage: preset.symbol).scaledFont(.callout.weight(.semibold))
                            if !preset.summary.isEmpty {
                                Text(preset.summary).scaledFont(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                }
                Text("Custom task is always available for your own instructions.").scaledFont(.caption).foregroundStyle(.secondary)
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
            try presets.setHiddenPresetIDs(hiddenPresetIDs)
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
