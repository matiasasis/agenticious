import SwiftUI
import AppKit

struct TaskSettingsView: View {
    @EnvironmentObject private var presets: TaskPresetStore
    @Environment(\.textScale) private var textScale
    @AppStorage("presetGuideExpanded") private var showsGuide = true
    @State private var editing: TaskTemplate?
    @State private var confirming: AppConfirmation?
    @State private var dropTarget: String?
    @State private var error: AppMessage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your agents. Your rules.").scaledFont(.system(size: 30, weight: .bold, design: .rounded))
                        Text("Hide presets from Summon and Stream Deck. Their keyboard shortcuts still work.")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("New preset", systemImage: "plus") { editing = TaskTemplate(name: "New preset") }
                        .buttonStyle(AgenticiousButtonStyle())
                }
                if let loadError = presets.loadError {
                    Text(loadError).foregroundStyle(.orange)
                    Button { NSWorkspace.shared.activateFileViewerSelecting([presets.url]) } label: {
                        Text("Show saved presets").scaledFont(.body)
                    }
                }
                guide
                orderPicker
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 280 * textScale), spacing: 16)], spacing: 16) {
                    ForEach(Array(presets.presets.enumerated()), id: \.element.id) { index, preset in
                        VStack(alignment: .leading, spacing: 14) {
                            HStack(spacing: 12) {
                                Image(systemName: preset.symbol)
                                    .scaledFont(.system(size: 18))
                                    .scaledFrame(width: 40, height: 40)
                                    .background(AgenticiousStyle.lime.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                                Text(preset.name).scaledFont(.title3.bold())
                                Spacer(minLength: 0)
                                Image(systemName: "line.3.horizontal")
                                    .foregroundStyle(.secondary)
                                    .help("Drag to reorder")
                            }
                            .foregroundStyle(preset.isHidden ? Color.secondary : AgenticiousStyle.lime)
                            Text(preset.summary.isEmpty ? "Your reusable agent prompt." : preset.summary)
                                .foregroundStyle(.secondary).lineLimit(3).scaledFrame(minHeight: 40, alignment: .topLeading)
                            HStack {
                                Text(preset.isOngoing ? "Ongoing" : "Task").fontWeight(.semibold)
                                if preset.shouldAutoFinalize { Text("· Auto-finalize") }
                                if !preset.skillPaths.isEmpty {
                                    Text("·  \(preset.skillPaths.count) attached skills")
                                }
                                if preset.isHidden {
                                    Spacer(minLength: 0)
                                    Label("Hidden", systemImage: "eye.slash").foregroundStyle(Color.secondary)
                                }
                            }
                            .scaledFont(.caption).foregroundStyle(AgenticiousStyle.violet)
                            HStack {
                                Button("Edit preset", systemImage: "pencil") { editing = preset }
                                    .buttonStyle(AgenticiousButtonStyle(isCompact: true))
                                Spacer()
                                if !preset.isCustom {
                                    visibilityButton(for: preset)
                                    Button("Delete preset", systemImage: "trash", role: .destructive) { confirmDeleting(preset) }
                                        .labelStyle(.iconOnly).buttonStyle(.borderless).tint(.red)
                                }
                            }
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 18))
                        .overlay(RoundedRectangle(cornerRadius: 18).stroke(AgenticiousStyle.lime, lineWidth: 2).opacity(dropTarget == preset.id ? 1 : 0))
                        .draggable(preset.id)
                        .dropDestination(for: String.self) { ids, _ in
                            guard let id = ids.first, id != preset.id else { return false }
                            move(id, to: index)
                            return true
                        } isTargeted: { dropTarget = $0 ? preset.id : (dropTarget == preset.id ? nil : dropTarget) }
                        .accessibilityAction(named: "Move earlier") { move(preset.id, to: index - 1) }
                        .accessibilityAction(named: "Move later") { move(preset.id, to: index + 1) }
                    }
                }
                Text("Saved on this Mac for your user account. Changes apply to new tasks; running agents keep their original prompts and modes.")
                    .scaledFont(.caption).foregroundStyle(.secondary)
            }
            .padding(28)
        }
        .sheet(item: $editing) { preset in
            PresetEditorSheet(preset: preset, isNew: !presets.presets.contains { $0.id == preset.id })
        }
        .appConfirmation($confirming)
        .appMessage($error)
    }

    private func visibilityButton(for preset: TaskTemplate) -> some View {
        let action = preset.isHidden ? "Show" : "Hide"
        return Button(action, systemImage: preset.isHidden ? "eye" : "eye.slash") {
            do { try presets.toggleVisibility(of: preset) }
            catch { self.error = AppMessage("Couldn't \(action.lowercased()) the preset", error.localizedDescription) }
        }
        .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
        .accessibilityLabel("\(action) \(preset.name)")
    }

    private var guide: some View {
        DisclosureGroup(isExpanded: $showsGuide) {
            PresetGuide().padding(.top, 12)
        } label: {
            Label("How presets work", systemImage: "questionmark.circle").scaledFont(.headline).foregroundStyle(AgenticiousStyle.violet)
        }
        .padding(20)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private var orderPicker: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Order in the Summon sheet").scaledFont(.headline)
                Text(presets.order == .arranged ? "Drag the cards below to arrange them."
                     : "The custom task first, then the presets you start most.")
                    .scaledFont(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            Picker("Order in the Summon sheet", selection: $presets.order) {
                ForEach(TaskPresetOrder.allCases) { Text($0.title).tag($0) }
            }
            .labelsHidden().pickerStyle(.segmented).fixedSize()
        }
        .padding(20)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private func move(_ id: String, to index: Int) {
        do { try presets.move(id: id, to: index) }
        catch { self.error = AppMessage("Couldn't move the preset", error.localizedDescription) }
    }

    private func confirmDeleting(_ preset: TaskTemplate) {
        confirming = AppConfirmation(title: "Delete this preset?", detail: "Existing agent sessions will be kept.",
                                     confirm: "Delete \(preset.name)") {
            do { try presets.remove(preset) }
            catch { self.error = AppMessage("Couldn't delete the preset", error.localizedDescription) }
        }
    }
}

private struct PresetEditorSheet: View {
    @EnvironmentObject private var presets: TaskPresetStore
    @Environment(\.dismiss) private var dismiss
    @State private var draft: TaskTemplate
    @State private var project = Project.none
    @State private var error: String?
    @State private var choosingIcon = false
    private let isNew: Bool

    /// Stands in for what gets typed when summoning, in the title and prompt previews.
    private static let exampleInput = "‹input›"

    init(preset: TaskTemplate, isNew: Bool) {
        _draft = State(initialValue: preset)
        self.isNew = isNew
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    identity
                    sessionMode
                    summonForm
                    promptSection
                    skills
                    preview
                }
                .padding(24)
            }
            footer
        }
        .frame(width: min(900, (NSScreen.main?.visibleFrame.width ?? 980) - 80),
               height: min(820, (NSScreen.main?.visibleFrame.height ?? 920) - 100))
        .background(AgenticiousStyle.ink)
        .tint(AgenticiousStyle.lime)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(spacing: 16) {
            Image(systemName: draft.symbol)
                .scaledFont(.system(size: 24))
                .foregroundStyle(AgenticiousStyle.lime)
                .scaledFrame(width: 44, height: 44)
                .background(AgenticiousStyle.lime.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
            VStack(alignment: .leading, spacing: 5) {
                Text(isNew ? "Shape a task preset" : "Edit preset")
                    .scaledFont(.system(size: 26, weight: .bold, design: .rounded))
                Text("Icon, prompt and skills. All yours.")
                    .scaledFont(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, 24).padding(.vertical, 18)
        .background(AgenticiousStyle.panel)
    }

    private var identity: some View {
        card("Identity", symbol: "person.crop.square") {
            HStack(alignment: .top, spacing: 16) {
                Button { choosingIcon.toggle() } label: {
                    VStack(spacing: 6) {
                        Image(systemName: draft.symbol).scaledFont(.system(size: 30))
                            .foregroundStyle(AgenticiousStyle.lime)
                            .scaledFrame(width: 76, height: 76)
                            .background(AgenticiousStyle.lime.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                            .overlay(RoundedRectangle(cornerRadius: 16).stroke(AgenticiousStyle.lime.opacity(0.5)))
                        Text("Change").scaledFont(.caption.weight(.semibold)).foregroundStyle(AgenticiousStyle.violet)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Icon")
                .accessibilityValue(draft.symbol)
                .popover(isPresented: $choosingIcon) {
                    PresetIconPicker(symbol: $draft.symbol) { choosingIcon = false }
                }
                VStack(alignment: .leading, spacing: 12) {
                    field("NAME") { TextField("Preset name", text: $draft.name).scaledFont(.title3.weight(.semibold)) }
                    field("DESCRIPTION") { TextField("What does this task do?", text: $draft.summary) }
                }
            }
        }
    }

    private var sessionMode: some View {
        card("Session mode", symbol: "clock") {
            HStack(spacing: 12) {
                modeOption(.task, title: "Task", symbol: "checklist",
                           detail: "Give the agent a specific goal, like fixing a bug or reviewing a pull request. It shows you its plan, tracks progress and marks the task done when it finishes.")
                modeOption(.ongoing, title: "Ongoing", symbol: "infinity",
                           detail: "Talk through an idea, try a prototype or refine a feature together. After each reply, the agent waits for your next message. You decide when to end the session.")
            }
            .fixedSize(horizontal: false, vertical: true)
            if !draft.isOngoing {
                Toggle("Auto-finalize", isOn: $draft.shouldAutoFinalize)
                    .toggleStyle(.switch)
                Text("Move completed tasks to History after the final reply. Cleanup runs automatically and may remove the worktree. Leave this off to ask follow-up questions first.")
                    .scaledFont(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func modeOption(_ mode: SessionMode, title: String, symbol: String, detail: String) -> some View {
        let selected = draft.sessionMode == mode
        let shape = RoundedRectangle(cornerRadius: 12)
        return Button { draft.sessionMode = mode } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Label(title, systemImage: symbol).scaledFont(.headline)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .accessibilityHidden(true)
                }
                .foregroundStyle(selected ? AgenticiousStyle.lime : Color.primary)
                Text(detail)
                    .scaledFont(.callout).foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14)
            .background(selected ? AgenticiousStyle.lime.opacity(0.08) : AgenticiousStyle.ink, in: shape)
            .overlay(shape.stroke(selected ? AgenticiousStyle.lime : AgenticiousStyle.violet.opacity(0.3)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var summonForm: some View {
        card("Task title", symbol: "rectangle.and.pencil.and.ellipsis") {
            field("INITIAL TITLE", caption: "{{input}} becomes what you typed. The agent suggests a short title when it starts.") {
                TextField("{{input}}", text: $draft.titlePattern).scaledFont(.body.monospaced())
            }
        }
    }

    private var promptSection: some View {
        card("Prompt", symbol: "text.alignleft",
             caption: "Selected skills are added automatically." +
                (draft.prompt.contains("{{input}}") ? "" : " Without {{input}}, what you type is added after the prompt.")) {
            VStack(alignment: .trailing, spacing: 10) {
                TextEditor(text: $draft.prompt)
                    .scaledFont(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 220)
                    .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AgenticiousStyle.violet.opacity(0.3)))
                    .accessibilityLabel("Preset prompt")
                Button("Add {{input}}", systemImage: "plus") { draft.prompt += draft.prompt.hasSuffix("\n") || draft.prompt.isEmpty ? "{{input}}" : "\n{{input}}" }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                    .disabled(draft.prompt.contains("{{input}}"))
            }
        }
    }

    private var skills: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("BROWSE SKILLS FROM").scaledFont(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1).foregroundStyle(.secondary)
                SkillProjectPicker(project: $project)
            }
            SkillSelectionField(paths: $draft.skillPaths, project: project)
        }
        .padding(18)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private var preview: some View {
        DisclosureGroup {
            Text(draft.instructions(for: Self.exampleInput))
                .scaledFont(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 10))
                .padding(.top, 10)
        } label: {
            Label("Preview the full prompt", systemImage: "eye").scaledFont(.headline).foregroundStyle(AgenticiousStyle.violet)
        }
        .padding(18)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let message = error ?? draft.validationMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill").scaledFont(.callout).foregroundStyle(.orange)
            } else {
                Text("⌘ Return to save").scaledFont(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel", role: .cancel) { dismiss() }
                .keyboardShortcut(.cancelAction)
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
            Button("Save preset", systemImage: "checkmark") {
                do { try presets.save(draft); dismiss() }
                catch { self.error = error.localizedDescription }
            }
            .keyboardShortcut(.return, modifiers: .command)
            .buttonStyle(AgenticiousButtonStyle())
            .disabled(draft.validationMessage != nil)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .background(AgenticiousStyle.panel)
        .overlay(alignment: .top) { Rectangle().fill(AgenticiousStyle.violet.opacity(0.2)).frame(height: 1) }
    }

    private func card(_ title: String, symbol: String, caption: String? = nil, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Label(title, systemImage: symbol).scaledFont(.headline).foregroundStyle(AgenticiousStyle.violet)
                if let caption { Text(caption).scaledFont(.caption).foregroundStyle(.secondary) }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }

    private func field(_ label: String, caption: String? = nil, @ViewBuilder input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).scaledFont(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1).foregroundStyle(.secondary)
            input()
                .textFieldStyle(.plain)
                .padding(10)
                .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AgenticiousStyle.violet.opacity(0.3)))
            if let caption { Text(caption).scaledFont(.caption).foregroundStyle(.secondary) }
        }
    }
}
