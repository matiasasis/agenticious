import SwiftUI
import AppKit
import Combine

struct NewTaskSheet: View {
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var presets: TaskPresetStore
    @EnvironmentObject private var history: PromptHistory
    @EnvironmentObject private var clients: AgentClients
    @Environment(\.dismiss) private var dismiss
    @Environment(\.textScale) private var textScale

    @AppStorage("lastTaskPreset") private var lastTaskPreset = "custom"
    @AppStorage("lastWorkspace") private var lastWorkspace = ""
    private let restoreTemplate: Bool
    /// Set in the floating Summon window, which isn't a SwiftUI presentation: `dismiss` has nothing to end there.
    private let host: SummonWindowHost?

    @AppStorage("lastAgent") private var agent: AgentKind = .claude
    @AppStorage("claudeModel") private var claudeModel = ""
    @AppStorage("claudeEffort") private var claudeEffort = ""
    @AppStorage("codexModel") private var codexModel = ""
    @AppStorage("codexEffort") private var codexEffort = ""
    @AppStorage("useWorktree") private var useWorktree = true
    @State private var project: Project
    @State private var template: TaskTemplate
    @StateObject private var repository = WorkspaceRepository()
    @State private var loadedPreset = false
    @State private var showingModels = false
    @State private var skillPaths: [String] = []
    @State private var task = ""
    @State private var taskReplacements = PassthroughSubject<String, Never>()
    @State private var launchError: String?
    @State private var images: [PastedImage] = []
    @State private var pasteMonitor: Any?
    @State private var catalog: [AgentKind: [ModelChoice]]

    init(project: Project, template: TaskTemplate? = nil, host: SummonWindowHost? = nil) {
        restoreTemplate = template == nil
        self.host = host
        _project = State(initialValue: project)
        _template = State(initialValue: template ?? .custom)
        _catalog = State(initialValue: Dictionary(uniqueKeysWithValues: AgentKind.allCases.map { ($0, ModelCatalog.models(for: $0)) }))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            TaskTemplatePicker(selection: $template, templates: presets.offeredPresets)
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    missionFields
                    imageAttachments
                    configurationFields
                    SkillSelectionField(paths: $skillPaths, project: project)
                    if let launchError {
                        Label(launchError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red).scaledFont(.callout)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
            footer
        }
        .frame(width: min(960, screen.width - 80), height: min(850, screen.height - 100))
        .background(AgenticiousStyle.ink)
        .tint(AgenticiousStyle.lime)
        .preferredColorScheme(.dark)
        .dropDestination(for: URL.self) { urls, _ in
            let dropped = urls.compactMap(PastedImage.init(file:))
            images += dropped
            return !dropped.isEmpty
        }
        .onAppear(perform: watchForPastedImages)
        .onDisappear { pasteMonitor.map(NSEvent.removeMonitor) }
        .onAppear {
            guard !loadedPreset else { return }
            loadedPreset = true
            agent = clients.preferred(agent)
            template = presets.preset(id: restoreTemplate ? lastTaskPreset : template.id)
            lastTaskPreset = template.id
            lastWorkspace = project.path ?? ""
            skillPaths = template.skillPaths
        }
        .onChange(of: template.id) { _, id in
            skillPaths = template.skillPaths
            lastTaskPreset = id
        }
        .onChange(of: project) { _, project in lastWorkspace = project.path ?? "" }
        .onReceive(presetRequests) { template = presets.preset(id: $0) }
        .task(id: project.path) { await repository.check(project.path) }
    }

    /// The floating window says which screen it opened on; `NSScreen.main` needn't be it while another app has the keyboard.
    private var screen: CGSize { (host?.visibleFrame ?? NSScreen.main?.visibleFrame)?.size ?? CGSize(width: 1040, height: 950) }

    private var presetRequests: AnyPublisher<String, Never> {
        host?.presetRequests.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()
    }

    private func close() {
        if let host { host.close() } else { dismiss() }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Image(systemName: "sparkles")
                .scaledFont(.system(size: 26))
                .foregroundStyle(AgenticiousStyle.lime)
                .scaledFrame(width: 44, height: 44)
                .background(AgenticiousStyle.lime.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 5) {
                Text("Summon an agent")
                    .scaledFont(.system(size: 26, weight: .bold, design: .rounded))
                Text("Choose a task. Add your skills. Let the magic happen.")
                    .scaledFont(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
        .background(AgenticiousStyle.panel)
    }

    private var missionFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Task input").scaledFont(.headline)
            SnippetEditor(text: $task, minHeight: 100, focusOnAppear: true, replacements: taskReplacements.eraseToAnyPublisher())
                .accessibilityLabel("Task input")
            Text("Describe the task and any context. Type ``` for a code snippet.")
                .scaledFont(.caption).foregroundStyle(.secondary)
            RecentInputsRow(inputs: history.recent(for: template.id, in: project),
                            use: taskReplacements.send,
                            remove: { history.remove($0, for: template.id, in: project) })
        }
    }

    private var imageAttachments: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !images.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(images) { image in
                            Image(nsImage: image.preview)
                                .resizable().scaledToFill()
                                .frame(width: 88, height: 88)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AgenticiousStyle.violet.opacity(0.3)))
                                .overlay(alignment: .topTrailing) {
                                    Button("Remove image", systemImage: "xmark.circle.fill") {
                                        images.removeAll { $0.id == image.id }
                                    }
                                    .labelStyle(.iconOnly).buttonStyle(.plain)
                                    .scaledFont(.title3).foregroundStyle(.white, .black.opacity(0.7))
                                    .padding(4)
                                }
                                .accessibilityLabel("Attached image")
                        }
                    }.padding(1)
                }.scrollIndicators(.hidden)
            }
            Label(images.isEmpty ? "Paste (⌘V) or drop images to show the agent." : "\(images.count) image\(images.count == 1 ? "" : "s") attached.",
                  systemImage: "photo.on.rectangle.angled")
                .scaledFont(.caption).foregroundStyle(.secondary)
        }
    }

    private var configurationFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Agent & workspace", systemImage: "slider.horizontal.3")
                .scaledFont(.headline).foregroundStyle(AgenticiousStyle.violet)
            HStack(spacing: 12) {
                ForEach(clients.enabled) { choice in
                    Button { agent = choice } label: {
                        HStack(spacing: 8) {
                            ProviderIcon(agent: choice).foregroundStyle(Color.primary)
                            Text(choice.displayName).scaledFont(.callout.weight(.semibold)).lineLimit(1)
                            Image(systemName: "checkmark.circle.fill").opacity(agent == choice ? 1 : 0)
                        }
                        .padding(.horizontal, 12).scaledFrame(height: 48)
                        .foregroundStyle(agent == choice ? AgenticiousStyle.lime : .primary)
                        .background(agent == choice ? AgenticiousStyle.lime.opacity(0.1) : AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(agent == choice ? AgenticiousStyle.lime : AgenticiousStyle.violet.opacity(0.25)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(agent == choice ? .isSelected : [])
                }
                modelPicker
            }
            thinkingEffort
            workspacePicker
            if !repository.isReady(for: project.path) {
                ProgressView("Checking workspace…").controlSize(.small).scaledFont(.caption)
            }
            if isGitProject && !template.isChat {
                Toggle(isOn: $useWorktree) {
                    HStack(spacing: 10) {
                        Image(systemName: "arrow.triangle.branch")
                            .foregroundStyle(AgenticiousStyle.violet)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Give this agent its own worktree").scaledFont(.callout.weight(.semibold))
                            Text("A separate branch and folder for this mission.")
                                .scaledFont(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
                .toggleStyle(.switch)
                .padding(12)
                .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 12))
                .help("Creates \(Worktrees.folder)/<task> on a new agenticious/<task> branch from the current HEAD, so agents in the same repo don't edit the same files.")
            }
        }
        .padding(18)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private var modelPicker: some View {
        Button { showingModels.toggle()        } label: {
            HStack(spacing: 12) {
                Image(systemName: "cpu").foregroundStyle(AgenticiousStyle.violet)
                VStack(alignment: .leading, spacing: 4) {
                    Text("MODEL").scaledFont(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
                    Text(selectedModel.name).scaledFont(.callout.weight(.semibold))
                }
                Spacer()
                Image(systemName: "chevron.up.chevron.down").scaledFont(.caption).foregroundStyle(AgenticiousStyle.violet)
            }
            .padding(.horizontal, 12).scaledFrame(height: 48)
            .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AgenticiousStyle.violet.opacity(0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showingModels) {
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Choose a model").scaledFont(.headline).padding(8)
                    ForEach(models) { model in
                        Button {
                            modelSelection.wrappedValue = model.id
                            showingModels = false
                        } label: {
                            HStack {
                                Text(model.name)
                                Spacer()
                                if selectedModel.id == model.id { Image(systemName: "checkmark").foregroundStyle(AgenticiousStyle.lime) }
                            }
                            .padding(10).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }.padding(8)
            }.frame(width: 340, height: modelListHeight)
                .background(AgenticiousStyle.panel)
        }
        .accessibilityLabel("Model")
        .accessibilityValue(selectedModel.name)
    }

    @ViewBuilder
    private var thinkingEffort: some View {
        if !selectedModel.efforts.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("THINKING EFFORT").scaledFont(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        effortChip("", title: defaultEffortName)
                        ForEach(selectedModel.efforts, id: \.self) { effort in
                            effortChip(effort, title: ModelCatalog.effortName(effort))
                        }
                    }.padding(1)
                }.scrollIndicators(.hidden)
            }
        }
    }

    private func effortChip(_ value: String, title: String) -> some View {
        Button { effortSelection.wrappedValue = value } label: {
            Text(title)
                .scaledFont(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(selectedEffort == value ? AgenticiousStyle.lime : .secondary)
                .background(selectedEffort == value ? AgenticiousStyle.lime.opacity(0.1) : AgenticiousStyle.ink, in: Capsule())
                .overlay(Capsule().stroke(selectedEffort == value ? AgenticiousStyle.lime : AgenticiousStyle.violet.opacity(0.25)))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Thinking effort: " + title)
        .accessibilityAddTraits(selectedEffort == value ? .isSelected : [])
    }

    private var workspacePicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("WORKSPACE").scaledFont(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
                Spacer()
                Button("Browse…", systemImage: "folder.badge.plus", action: addFolder)
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(projectChoices) { choice in
                            SummonChoiceCard(
                                title: choice.name,
                                subtitle: choice.path.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path } ?? "Ideas without a codebase",
                                symbol: choice.symbol,
                                isSelected: project == choice
                            ) { project = choice }
                            .scaledFrame(width: 200)
                            .id(choice.id)
                            .help(choice.path ?? "Run from your home folder")
                        }
                    }.padding(1)
                }
                .scrollIndicators(.hidden)
                .onAppear { proxy.scrollTo(project.id, anchor: .center) }
                .onChange(of: project) { _, selected in proxy.scrollTo(selected.id, anchor: .center) }
            }
            if let path = project.path {
                Text(path).scaledFont(.caption.monospaced()).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle).help(path)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text("⌘ Return to summon")
                .scaledFont(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Cancel", role: .cancel, action: close)
                .keyboardShortcut(.cancelAction)
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
            Button(template.isChat ? "Start chat" : "Start agent", systemImage: template.isChat ? "bubble.left.and.bubble.right" : "sparkles", action: start)
                .keyboardShortcut(.return, modifiers: .command)
                .buttonStyle(AgenticiousButtonStyle())
                .disabled(!canStart)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .background(AgenticiousStyle.panel)
        .overlay(alignment: .top) { Rectangle().fill(AgenticiousStyle.violet.opacity(0.2)).frame(height: 1) }
    }

    private var canStart: Bool {
        repository.isReady(for: project.path) &&
            !task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Favorites, "No project", and the preset project in case it isn't a favorite.
    private var projectChoices: [Project] {
        var choices = store.favorites + [.none]
        if !choices.contains(project) { choices.insert(project, at: 0) }
        return choices
    }

    private var models: [ModelChoice] { catalog[agent] ?? [] }

    /// The heading and each model are one 16 pt line inside fixed padding, so only that line grows with the text.
    private var modelListHeight: CGFloat {
        min(CGFloat(models.count * 40 + 60) + CGFloat(models.count + 1) * 16 * (textScale - 1), 380)
    }

    /// Remembered per agent. A model that's no longer offered falls back to Default.
    private var selectedModel: ModelChoice {
        let id = agent == .claude ? claudeModel : codexModel
        return models.first { $0.id == id } ?? models[0]
    }

    /// An effort the selected model doesn't support falls back to Default.
    private var selectedEffort: String {
        let effort = agent == .claude ? claudeEffort : codexEffort
        return selectedModel.efforts.contains(effort) ? effort : ""
    }

    private var modelSelection: Binding<String> {
        Binding(get: { selectedModel.id }, set: { if agent == .claude { claudeModel = $0 } else { codexModel = $0 } })
    }

    private var effortSelection: Binding<String> {
        Binding(get: { selectedEffort }, set: { if agent == .claude { claudeEffort = $0 } else { codexEffort = $0 } })
    }

    private var defaultEffortName: String {
        selectedModel.defaultEffort.map { "Default (\(ModelCatalog.effortName($0)))" } ?? "Default"
    }

    private var isGitProject: Bool {
        repository.isRepository(project.path)
    }

    private func addFolder() {
        if let url = FolderPicker.choose(startingAt: project.path) { project = store.addFavorite(url) }
    }

    /// Text fields don't take images, so ⌘V with an image on the clipboard attaches it instead; text pastes as usual.
    private func watchForPastedImages() {
        guard pasteMonitor == nil else { return }
        pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // The sheet and the floating window can be open together; each attaches only what's pasted into its own window.
            guard let window = event.window, host.map({ $0.window === window }) ?? !(window is SummonPanel),
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  (event.characters(byApplyingModifiers: .command) ?? event.charactersIgnoringModifiers) == "v" else { return event }
            let pasted = PastedImage.read(from: .general)
            guard !pasted.isEmpty else { return event }
            images += pasted
            return nil
        }
    }

    private func start() {
        guard canStart else { return }
        do {
            let prompt = try TaskPrompt(template: template, input: task, notes: "", skillPaths: skillPaths)
            try store.launch(
                task: prompt.title,
                prompt: prompt.instructions,
                agent: agent,
                model: selectedModel.isDefault ? nil : selectedModel,
                effort: selectedEffort.isEmpty ? nil : selectedEffort,
                project: project,
                isolated: isGitProject && useWorktree && !template.isChat,
                taskType: TaskType(template: template, input: task, notes: ""),
                images: images,
                select: host?.showsNewAgent() ?? true
            )
            presets.recordUse(of: template)
            history.record(task, for: template.id, in: project)
            close()
        } catch {
            launchError = error.localizedDescription
        }
    }
}

/// Tasks wrap into a grid of at most two rows; the rest sit behind "more", with the selected task always shown.
private struct TaskTemplatePicker: View {
    @Binding var selection: TaskTemplate
    let templates: [TaskTemplate]
    @State private var width: CGFloat = 900
    @State private var showingAll = false
    @Environment(\.textScale) private var textScale

    /// Wider with the text, so a task name that fits today still fits.
    private var chipWidth: CGFloat { 180 * textScale }
    private static let spacing: CGFloat = 8
    private static let rows = 2

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose a task").scaledFont(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: chipWidth), spacing: Self.spacing)], alignment: .leading, spacing: Self.spacing) {
                ForEach(visible) { chip($0) }
                if overflows { moreButton }
            }
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { width = proxy.size.width }
                        .onChange(of: proxy.size.width) { _, newWidth in width = newWidth }
                }
            }
            Text(selection.summary)
                .scaledFont(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Matches how an adaptive grid fills its width, so "more" lands in the last slot of the second row.
    private var capacity: Int {
        max(1, Int((width + Self.spacing) / (chipWidth + Self.spacing))) * Self.rows
    }

    private var overflows: Bool { templates.count > capacity }

    private var visible: [TaskTemplate] {
        guard overflows, !showingAll else { return templates }
        var shown = Array(templates.prefix(capacity - 1))
        if !shown.contains(where: { $0.id == selection.id }), let selected = templates.first(where: { $0.id == selection.id }) {
            shown[shown.count - 1] = selected
        }
        return shown
    }

    private func chip(_ template: TaskTemplate) -> some View {
        let isSelected = selection.id == template.id
        return Button { selection = template } label: {
            HStack(spacing: 8) {
                Image(systemName: template.symbol).scaledFont(.callout)
                Text(template.shortName).scaledFont(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "checkmark.circle.fill").opacity(isSelected ? 1 : 0)
            }
            .padding(.horizontal, 12).scaledFrame(height: 40)
            .foregroundStyle(isSelected ? AgenticiousStyle.lime : .primary)
            .background(isSelected ? AgenticiousStyle.lime.opacity(0.1) : AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(isSelected ? AgenticiousStyle.lime : AgenticiousStyle.violet.opacity(0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(template.name)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .help(template.summary.isEmpty ? template.name : template.name + " · " + template.summary)
    }

    private var moreButton: some View {
        Button { withAnimation(.snappy) { showingAll.toggle() } } label: {
            Label(showingAll ? "Show less" : "\(templates.count - visible.count) more", systemImage: showingAll ? "chevron.up" : "ellipsis")
                .scaledFont(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity).scaledFrame(height: 40)
                .foregroundStyle(AgenticiousStyle.violet)
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(AgenticiousStyle.violet.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showingAll ? "Show fewer tasks" : "Show all tasks")
    }
}

private struct SummonChoiceCard: View {
    let title: String
    let subtitle: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).scaledFont(.callout)
                Text(title).scaledFont(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isSelected ? AgenticiousStyle.lime : AgenticiousStyle.violet.opacity(0.5))
            }
            .padding(.horizontal, 12).scaledFrame(height: 40)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(isSelected ? AgenticiousStyle.lime : .primary)
            .background(isSelected ? AgenticiousStyle.lime.opacity(0.1) : AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12)
                .stroke(isSelected ? AgenticiousStyle.lime : AgenticiousStyle.violet.opacity(isHovered ? 0.7 : 0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title + ", " + subtitle)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
