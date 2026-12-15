import SwiftUI
import AppKit
import Combine

struct NewTaskSheet: View {
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var presets: TaskPresetStore
    @EnvironmentObject private var history: PromptHistory
    @EnvironmentObject private var clients: AgentClients
    @EnvironmentObject private var modelNews: ModelNews
    @EnvironmentObject private var updates: UpdateCenter
    @Environment(\.dismiss) private var dismiss
    @Environment(\.textScale) private var textScale

    @State private var target: SummonTarget
    /// Set in the floating Summon window, which isn't a SwiftUI presentation: `dismiss` has nothing to end there.
    private let host: SummonWindowHost?
    /// Opened from a project's own +: that's the project, so the title names it without offering others.
    private let projectIsFixed: Bool

    @AppStorage("lastAgent") private var lastAgent: AgentKind = .claude
    @AppStorage("claudeModel") private var claudeModel = ""
    @AppStorage("claudeEffort") private var claudeEffort = ""
    @AppStorage("codexModel") private var codexModel = ""
    @AppStorage("codexEffort") private var codexEffort = ""
    @AppStorage("useWorktree") private var defaultWorktree = true
    @State private var project: Project
    @State private var template: TaskTemplate
    @StateObject private var repository = WorkspaceRepository()
    @State private var loadedPreset = false
    @State private var showingModels = false
    @State private var showingEfforts = false
    @State private var showingProjects = false
    @State private var skillPaths: [String] = []
    @State private var task = ""
    @State private var taskReplacements = PassthroughSubject<String, Never>()
    @State private var launchError: String?
    @State private var images: [PastedImage] = []
    @State private var pasteMonitor: Any?
    @State private var catalog: [AgentKind: ModelMenu]
    @State private var showingAllVersions = false
    @State private var contentHeight: CGFloat = 0
    @State private var visibleHeight: CGFloat = 0
    @State private var taskInputExtra: CGFloat = 0
    @State private var taskInputHeight: CGFloat = 0

    init(target: SummonTarget, lastProject: Project, host: SummonWindowHost? = nil, projectIsFixed: Bool = false) {
        _target = State(initialValue: target)
        self.host = host
        self.projectIsFixed = projectIsFixed
        _project = State(initialValue: target.project ?? lastProject)
        _template = State(initialValue: .custom)
        _catalog = State(initialValue: Dictionary(uniqueKeysWithValues: AgentKind.allCases.map { ($0, ModelCatalog.menu(for: $0)) }))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            TaskTemplatePicker(selection: Binding(get: { template }, set: selectPreset),
                               templates: presets.offeredPresets(including: template.id))
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    missionFields
                    imageAttachments
                    agentFields
                    optionFields
                    if let launchError {
                        Label(launchError, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red).scaledFont(.callout)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .background { heightReader { contentHeight = $0 } }
            }
            .background { heightReader { visibleHeight = $0 } }
            .onChange(of: contentHeight) { growTaskInput() }
            .onChange(of: visibleHeight) { growTaskInput() }
            footer
        }
        .frame(width: min(1080, screen.width - 80), height: min(920, screen.height - 100))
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
            selectPreset(target.preset(for: project, in: presets))
            loadedPreset = true
        }
        .onReceive(requests) { request in
            target = request
            project = request.project ?? store.lastUsedProject
            selectPreset(request.preset(for: project, in: presets))
            launchError = nil
        }
        .task(id: project.path) { await repository.check(project.path) }
        .onChange(of: project, initial: true) { _, project in
            updates.configure(project: project, agents: clients.enabled)
            Task { await updates.checkIfDue(announcing: false) }
        }
        .onChange(of: updates.catalogRevision) {
            catalog = Dictionary(uniqueKeysWithValues: clients.enabled.map { ($0, ModelCatalog.menu(for: $0)) })
        }
    }

    /// The floating window says which screen it opened on; `NSScreen.main` needn't be it while another app has the keyboard.
    private var screen: CGSize { (host?.visibleFrame ?? NSScreen.main?.visibleFrame)?.size ?? CGSize(width: 1160, height: 1020) }

    private var requests: AnyPublisher<SummonTarget, Never> {
        host?.requests.eraseToAnyPublisher() ?? Empty().eraseToAnyPublisher()
    }

    private var agent: AgentKind { clients.preferred(target.agent ?? lastAgent) }

    private func selectAgent(_ choice: AgentKind) {
        guard choice != agent else { return }
        target.chooseAgent(nil)
        lastAgent = choice
    }

    private var worktreeSelection: Binding<Bool> {
        Binding(get: { target.useWorktree ?? defaultWorktree }, set: { value in
            if target.useWorktree == nil { defaultWorktree = value }
            else { target.useWorktree = value }
        })
    }

    private func selectPreset(_ preset: TaskTemplate) {
        if template.id != preset.id || !loadedPreset { skillPaths = preset.skillPaths }
        template = preset
        presets.remember(preset, for: project)
    }

    private func selectProject(_ choice: Project) {
        guard choice != project else { return }
        project = choice
        selectPreset(presets.lastPreset(for: choice))
    }

    private func close() {
        if let host { host.close() } else { dismiss() }
    }

    private var header: some View {
        HStack(spacing: 16) {
            Image(systemName: "sparkles")
                .scaledFont(.system(size: 20))
                .foregroundStyle(AgenticiousStyle.lime)
                .scaledFrame(width: 38, height: 38)
                .background(AgenticiousStyle.lime.opacity(0.1), in: RoundedRectangle(cornerRadius: 13))
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .center, spacing: 7) {
                    Text(project.path == nil ? "Summon an agent ·" : "Summon an agent for")
                        .layoutPriority(1)
                    projectTitle
                }
                .scaledFont(.system(size: 20, weight: .bold, design: .rounded))
                .lineLimit(1)
                Text(project.path ?? "For ideas and questions that don't need a codebase.")
                    .scaledFont(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).truncationMode(.middle)
                    .help(project.path ?? "")
            }
            Spacer(minLength: 0)
            if !repository.isReady(for: project.path) {
                ProgressView("Checking project…").controlSize(.small).scaledFont(.caption)
            }
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
        .background(AgenticiousStyle.panel)
    }

    @ViewBuilder
    private var projectTitle: some View {
        let name = HStack(alignment: .center, spacing: 7) {
            ProjectSymbol(project: project, size: 20)
            Text(project.name).foregroundStyle(AgenticiousStyle.lime).truncationMode(.middle)
        }
        if projectIsFixed {
            name
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Project: " + project.name)
        } else {
            projectPicker(name)
        }
    }

    private func projectPicker(_ name: some View) -> some View {
        Button { showingProjects.toggle() } label: {
            HStack(alignment: .center, spacing: 7) {
                name
                Image(systemName: "chevron.down")
                    .scaledFont(.system(size: 12, weight: .bold))
                    .foregroundStyle(AgenticiousStyle.lime.opacity(0.8))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Change the project this agent works in")
        .accessibilityLabel("Project")
        .accessibilityValue(project.name)
        .popover(isPresented: $showingProjects, arrowEdge: .bottom) {
            DropdownList(title: "Choose a project", width: 360) {
                ForEach(projectChoices) { choice in
                    DropdownRow(title: choice.name, detail: choice.path.map { URL(fileURLWithPath: $0).deletingLastPathComponent().path }
                                    ?? "Ideas without a codebase",
                                project: choice, isSelected: project == choice) {
                        selectProject(choice)
                        showingProjects = false
                    }
                    .help(choice.path ?? "Run from your home folder")
                }
                Divider().padding(.vertical, 4)
                DropdownRow(title: "Choose a folder…", symbol: "folder.badge.plus", isSelected: false) {
                    showingProjects = false
                    addFolder()
                }
            }
        }
    }

    /// Task input takes whatever room the sheet has left below its fields, so there's no empty band at the bottom.
    /// It gives the room back when something else needs it (an image, a longer task, a larger text size).
    /// Grown from the box's real height, which long text can push past its minimum.
    private func growTaskInput() {
        let spare = visibleHeight - contentHeight
        guard visibleHeight > 0, taskInputHeight > 0, abs(spare) > 1 else { return }
        taskInputExtra = max(0, taskInputHeight + spare - 100)
    }

    private func heightReader(_ update: @escaping (CGFloat) -> Void) -> some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { update(proxy.size.height) }
                .onChange(of: proxy.size.height) { _, height in update(height) }
        }
    }

    private var missionFields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Task input").scaledFont(.headline)
            SnippetEditor(text: $task, minHeight: 100 + taskInputExtra, maxHeight: max(320, 100 + taskInputExtra),
                          focusOnAppear: true, replacements: taskReplacements.eraseToAnyPublisher())
                .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AgenticiousStyle.violet.opacity(0.3)))
                .background { heightReader { taskInputHeight = $0 } }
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
                ImageAttachmentStrip(images: $images)
            }
            Label(images.isEmpty ? "Paste (⌘V) or drop images to show the agent." : "\(images.count) image\(images.count == 1 ? "" : "s") attached.",
                  systemImage: "photo.on.rectangle.angled")
                .scaledFont(.caption).foregroundStyle(.secondary)
        }
    }

    /// Agent, model and thinking effort on one row.
    private var agentFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Agent", systemImage: "slider.horizontal.3")
                .scaledFont(.headline).foregroundStyle(AgenticiousStyle.violet)
            HStack(spacing: 10) {
                ForEach(clients.enabled) { choice in
                    Button { selectAgent(choice) } label: {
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
                    .fixedSize()
                    .accessibilityAddTraits(agent == choice ? .isSelected : [])
                }
                modelPicker
                effortPicker
            }
            if let release = updates.releases[agent],
               updates.directory == (project.path ?? FileManager.default.homeDirectoryForCurrentUser.path) {
                // The model list came from a newer CLI than this one (another app's copy of it), so the model may be
                // refused: say so, and don't offer to put the update off.
                let mayBeRefused = !selectedModel.isDefault && menu.mayNeedNewerCLI(than: release.installation.version)
                if mayBeRefused && !release.available {
                    Text("\(modelValue.name) may need a newer \(agent.displayName) than \(release.installation.version), and there's no newer one for your installation yet. Default always works.")
                        .scaledFont(.callout).fixedSize(horizontal: false, vertical: true)
                } else if release.available, mayBeRefused || !updates.isPostponed(.provider(release)) {
                    HStack {
                        Text(updates.errors[agent] ?? (mayBeRefused
                            ? "\(modelValue.name) may need a newer \(agent.displayName) than \(release.installation.version). Update to \(release.latest) first (recommended)."
                            : "\(agent.displayName) \(release.latest) is available."))
                            .scaledFont(.callout).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if !mayBeRefused { Button("Later") { updates.postpone(.provider(release)) }.buttonStyle(.plain) }
                        ToolUpdateButton(update: .provider(release))
                    }
                }
            }
        }
        .padding(18)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private var modelPicker: some View {
        // The agent whose list is open: the click that closes it may be the one switching agents.
        let shown = agent
        return SummonDropdown(symbol: "cpu", caption: "MODEL", value: modelValue.name, note: modelValue.note,
                              badge: newModels.isEmpty ? nil : "NEW", isPresented: $showingModels) {
            DropdownList(title: showingAllVersions ? "Every version" : "Choose a model", width: 360) {
                if showingAllVersions { allVersions } else { newestModels }
            }
            .onDisappear {
                modelNews.markSeen(shown)
                showingAllVersions = false
            }
        }
        .help(newModels.isEmpty ? "" : "New: " + newModels.values.sorted().joined(separator: ", "))
    }

    private var modelValue: (name: String, note: String?) {
        let model = selectedModel
        if model.isDefault { return (model.name, nil) }
        guard menu.isLatest(model) else { return (model.name, "this version") }
        return (model.version.map { "\(model.name) \($0)" } ?? model.name, "latest available " + model.name)
    }

    /// Default and one choice per family, each always running that family's newest version.
    @ViewBuilder
    private var newestModels: some View {
        Text("Latest available in each family").scaledFont(.caption).foregroundStyle(.secondary).padding(.horizontal, 8)
        ForEach(menu.latest) { model in
            DropdownRow(title: model.name, detail: newModels[model.id].flatMap { $0 == model.name ? nil : "Now runs \($0)" },
                        trailing: model.version, badge: newModels[model.id] == nil ? nil : "NEW",
                        isSelected: selectedModel.id == model.id) { pickModel(model) }
                .help(model.isDefault ? "Whatever \(agent.displayName) is set to use on its own." : "")
        }
        if !menu.isLatest(selectedModel) {
            DropdownRow(title: selectedModel.name, detail: "This version only", isSelected: true) { pickModel(selectedModel) }
        }
        if !menu.families.flatMap(\.versions).isEmpty {
            Divider().padding(.vertical, 4)
            DropdownRow(title: "Use a different version…", symbol: "clock.arrow.circlepath", showsChevron: true, isSelected: false) {
                showingAllVersions = true
            }
        }
    }

    /// Every version, grouped by family and newest first. Picking one keeps it until you choose another.
    @ViewBuilder
    private var allVersions: some View {
        DropdownRow(title: "Back to newest versions", symbol: "chevron.left", isSelected: false) { showingAllVersions = false }
        ForEach(menu.families.filter { !$0.versions.isEmpty }) { family in
            Text(family.newest.name.uppercased())
                .scaledFont(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.top, 8)
            ForEach(family.versions) { model in
                DropdownRow(title: model.name, isSelected: selectedModel.id == model.id) { pickModel(model) }
            }
        }
    }

    private func pickModel(_ model: ModelChoice) {
        if target.agent == agent { target.chooseModel(model.id) }
        else if agent == .claude { claudeModel = model.id }
        else { codexModel = model.id }
        showingModels = false
    }

    /// What the model news marks "New" for this agent. A Codex model's note is its own name, so the row doesn't repeat it.
    private var newModels: [String: String] {
        (modelNews.fresh[agent] ?? [:]).filter { id, _ in models.contains { $0.id == id } }
    }

    private var effortPicker: some View {
        let efforts = selectedModel.efforts
        return SummonDropdown(symbol: "brain", caption: "THINKING EFFORT",
                              value: efforts.isEmpty ? "Not adjustable" : selectedEffort.isEmpty ? defaultEffortName : ModelCatalog.effortName(selectedEffort),
                              isPresented: $showingEfforts) {
            DropdownList(title: "Thinking effort", width: 260) {
                DropdownRow(title: defaultEffortName, isSelected: selectedEffort.isEmpty) { pickEffort("") }
                ForEach(efforts, id: \.self) { effort in
                    DropdownRow(title: ModelCatalog.effortName(effort), isSelected: selectedEffort == effort) { pickEffort(effort) }
                }
            }
        }
        .disabled(efforts.isEmpty)
        .help(efforts.isEmpty ? "This model doesn't offer a choice of thinking effort." : "How long the agent thinks before it acts. Higher is slower and uses more of your limits.")
    }

    private func pickEffort(_ effort: String) {
        if target.agent == agent { target.effort = effort }
        else if agent == .claude { claudeEffort = effort }
        else { codexEffort = effort }
        showingEfforts = false
    }

    /// The worktree switch and the skills, side by side; skills take the row when there's no worktree to offer.
    private var optionFields: some View {
        HStack(alignment: .top, spacing: 12) {
            if isGitProject { optionCard(worktreeToggle) }
            optionCard(SummonSkillsCard(paths: $skillPaths, project: project))
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Both cards stretch to the taller one's height.
    private func optionCard(_ content: some View) -> some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private var worktreeToggle: some View {
        Toggle(isOn: worktreeSelection) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "arrow.triangle.branch")
                    .foregroundStyle(AgenticiousStyle.violet)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Own worktree (recommended)").scaledFont(.callout.weight(.semibold))
                    Text("The agent works in a separate copy of the project, so agents running side by side don't change the same files.")
                        .scaledFont(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
        }
        .toggleStyle(.switch)
        .help("Creates \(Worktrees.folder)/<task> on a new agenticious/<task> branch from the current HEAD, so agents in the same repo don't edit the same files.")
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Text("⌘ Return to summon")
                .scaledFont(.caption).foregroundStyle(.secondary)
            Spacer()
            Button("Cancel", role: .cancel, action: close)
                .keyboardShortcut(.cancelAction)
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
            Button(template.isOngoing ? "Start session" : "Start agent", systemImage: template.isOngoing ? "bubble.left.and.bubble.right" : "sparkles", action: start)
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

    private var menu: ModelMenu { catalog[agent] ?? ModelCatalog.menu(for: agent) }
    private var models: [ModelChoice] { menu.all }

    private var selectedModel: ModelChoice {
        let lastModel = agent == .claude ? claudeModel : codexModel
        let id = target.agent == agent ? target.modelID : lastModel
        return models.first { $0.id == id } ?? menu.defaultChoice
    }

    private var selectedEffort: String {
        let lastEffort = agent == .claude ? claudeEffort : codexEffort
        let effort = target.agent == agent ? target.effort : lastEffort
        return selectedModel.efforts.contains(effort) ? effort : ""
    }

    private var defaultEffortName: String {
        selectedModel.defaultEffort.map { "Default (\(ModelCatalog.effortName($0)))" } ?? "Default"
    }

    private var isGitProject: Bool {
        repository.isRepository(project.path)
    }

    private func addFolder() {
        if let url = FolderPicker.choose(startingAt: project.path) { selectProject(store.addFavorite(url)) }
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
                model: selectedModel.isDefault ? nil : menu.launchChoice(selectedModel),
                effort: selectedEffort.isEmpty ? nil : selectedEffort,
                project: project,
                isolated: isGitProject && worktreeSelection.wrappedValue,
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
            HStack(spacing: 10) {
                if selection.isOngoing {
                    Label("Ongoing", systemImage: "infinity")
                        .scaledFont(.callout.weight(.semibold)).foregroundStyle(AgenticiousStyle.violet)
                        .help("The agent waits for your next message until you end the session.")
                } else if selection.shouldAutoFinalize {
                    Label("Auto-finalize", systemImage: "archivebox")
                        .scaledFont(.callout.weight(.semibold)).foregroundStyle(AgenticiousStyle.violet)
                        .help("When done, this task moves to History and runs cleanup automatically.")
                }
                Text(selection.summary)
                    .scaledFont(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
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

/// A labeled box that opens a list, like the model and thinking-effort choices.
private struct SummonDropdown<List: View>: View {
    let symbol: String
    let caption: String
    let value: String
    var note: String?
    var badge: String?
    @Binding var isPresented: Bool
    @ViewBuilder let list: () -> List
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button { isPresented.toggle() } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol).foregroundStyle(AgenticiousStyle.violet)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(caption).scaledFont(.system(size: 9, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
                        if let badge { NewBadge(text: badge) }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(value).scaledFont(.callout.weight(.semibold)).lineLimit(1)
                        if let note { Text(note).scaledFont(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").scaledFont(.caption).foregroundStyle(AgenticiousStyle.violet)
            }
            .padding(.horizontal, 12).scaledFrame(height: 48)
            .frame(maxWidth: .infinity)
            .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AgenticiousStyle.violet.opacity(0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .opacity(isEnabled ? 1 : 0.5)
        }
        .buttonStyle(.plain)
        .popover(isPresented: $isPresented, arrowEdge: .bottom, content: list)
        .accessibilityLabel(caption.capitalized)
        .accessibilityValue(note.map { value + ", " + $0 } ?? value)
    }
}

/// A popover list as tall as its rows, scrolling only past `maxHeight`.
private struct DropdownList<Rows: View>: View {
    let title: String
    let width: CGFloat
    var maxHeight: CGFloat = 440
    @ViewBuilder let rows: () -> Rows
    @State private var contentHeight: CGFloat?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).scaledFont(.headline).padding(8)
                rows()
            }
            .padding(8)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { contentHeight = proxy.size.height }
                        .onChange(of: proxy.size.height) { _, height in contentHeight = height }
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: width, height: min(contentHeight ?? maxHeight, maxHeight))
        .background(AgenticiousStyle.panel)
    }
}

struct DropdownRow: View {
    let title: String
    var detail: String?
    var symbol: String?
    /// Shows this project's own icon, or its symbol, where `symbol` would go.
    var project: Project?
    var trailing: String?
    var badge: String?
    var showsChevron = false
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let project {
                    ProjectSymbol(project: project, size: 18).foregroundStyle(accent).scaledFrame(width: 18)
                } else if let symbol {
                    Image(systemName: symbol).foregroundStyle(accent).scaledFrame(width: 18)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title).lineLimit(1)
                        if let badge { NewBadge(text: badge) }
                    }
                    if let detail {
                        Text(detail).scaledFont(.caption).foregroundStyle(secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 8)
                if let trailing { Text(trailing).scaledFont(.callout.monospacedDigit()).foregroundStyle(secondary) }
                if showsChevron { Image(systemName: "chevron.right").foregroundStyle(secondary) }
                Image(systemName: "checkmark").foregroundStyle(AgenticiousStyle.lime).opacity(isSelected ? 1 : 0)
            }
            .scaledFont(.body)
            .foregroundStyle(isHovered ? AgenticiousStyle.lime : Color.primary)
            .padding(.horizontal, 10)
            .padding(.vertical, project == nil ? 10 : 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The whole line lights up under the pointer, edge to edge.
            .background(AgenticiousStyle.lime.opacity(isHovered ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(AgenticiousStyle.lime.opacity(isHovered ? 0.5 : 0)))
            .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var accent: Color { isHovered ? AgenticiousStyle.lime : AgenticiousStyle.violet }
    private var secondary: Color { isHovered ? AgenticiousStyle.lime.opacity(0.75) : Color.secondary }
}

private struct NewBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .scaledFont(.system(size: 9, weight: .heavy, design: .monospaced))
            .padding(.horizontal, 5).padding(.vertical, 1)
            .foregroundStyle(AgenticiousStyle.ink)
            .background(AgenticiousStyle.lime, in: Capsule())
    }
}

/// Skills are extra: an agent already picks up the skills installed for it. Choosing some here tells it to follow them.
private struct SummonSkillsCard: View {
    @Binding var paths: [String]
    let project: Project
    @State private var choosing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "books.vertical").foregroundStyle(AgenticiousStyle.violet)
                Text("Skills").scaledFont(.callout.weight(.semibold))
                Text("OPTIONAL")
                    .scaledFont(.system(size: 9, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .foregroundStyle(.secondary)
                    .overlay(Capsule().stroke(AgenticiousStyle.violet.opacity(0.4)))
                Spacer(minLength: 8)
                Button(paths.isEmpty ? "Add skills" : "Change", systemImage: paths.isEmpty ? "plus" : "slider.horizontal.3") { choosing = true }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            }
            Text(note)
                .scaledFont(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ForEach(paths, id: \.self) { path in
                HStack(spacing: 8) {
                    Image(systemName: "book.closed").foregroundStyle(AgenticiousStyle.lime)
                    Text(URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent)
                        .scaledFont(.callout.weight(.semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    Button("Remove skill", systemImage: "xmark.circle") { paths.removeAll { $0 == path } }
                        .labelStyle(.iconOnly).buttonStyle(.borderless)
                }
                .help(path)
            }
        }
        .sheet(isPresented: $choosing) {
            SkillPickerSheet(project: project, initialPaths: paths) { paths = $0 }
        }
    }

    private var note: String {
        let installed = project.path == nil ? "their own installed skills" : "their own installed skills, and this project's,"
        return paths.isEmpty
            ? "You can skip this. Claude Code and Codex already use \(installed) when they fit the task. Add one here to make sure the agent follows it."
            : "The agent will be asked to follow these, on top of the skills it already uses."
    }
}
