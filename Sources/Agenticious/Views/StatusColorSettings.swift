import SwiftUI

struct StatusColorSettings: View {
    @AppStorage(StatusPalette.key) private var palette = StatusPalette()
    @Environment(\.textScale) private var textScale
    @State private var selected = StatusKind.ready

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Status colors").scaledFont(.headline)
                Spacer()
                Button("Restore defaults") { palette = StatusPalette() }
                    .disabled(palette == StatusPalette())
                    .help("Restore all status colors")
            }
            Text("Select a status to change its color across the app. Ready means you can follow up at any time.")
                .scaledFont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 156 * textScale))], spacing: 6) {
                ForEach(StatusKind.allCases, id: \.self) { kind in
                    statusButton(kind)
                }
            }
            Divider()
            HStack {
                Text(selected.label).scaledFont(.headline)
                Spacer()
                ColorPicker("Custom", selection: customColor(for: selected), supportsOpacity: false)
                    .id(selected)
                    .fixedSize()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 30 * textScale), spacing: 6)], spacing: 8) {
                ForEach(StatusSwatch.allCases, id: \.self) { swatch in
                    colorButton(swatch.name, rgb: swatch.rawValue)
                }
            }
            if let example = Self.examples[selected] {
                SessionRow(session: example, isSelected: false)
                    .frame(maxWidth: 340 * textScale)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .environment(\.statusPalette, palette)
    }

    private func statusButton(_ kind: StatusKind) -> some View {
        Button { selected = kind } label: {
            HStack(spacing: 8) {
                StatusIcon(status: kind).accessibilityHidden(true)
                Text(kind.label).scaledFont(.callout).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(palette.color(kind).opacity(selected == kind ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(selected == kind ? Color.primary.opacity(0.7) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.label)
        .accessibilityAddTraits(selected == kind ? .isSelected : [])
    }

    private func colorButton(_ name: String, rgb: Int) -> some View {
        let chosen = palette[selected] == rgb
        return Button { palette[selected] = rgb } label: {
            Circle().fill(Color(rgb: rgb)).scaledFrame(width: 24, height: 24)
                .overlay {
                    if chosen { Image(systemName: "checkmark").scaledFont(.caption.weight(.bold)).foregroundStyle(.black) }
                }
                .padding(3)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    private func customColor(for kind: StatusKind) -> Binding<Color> {
        Binding { palette.color(kind) } set: { palette[kind] = $0.statusRGB }
    }

    static let examples: [StatusKind: AgentSession] = {
        let statuses: [SessionStatus] = [
            .working, .yourTurn, .waiting, .needsYou("Which workspace should I use?"), .permissionRequired("Run the tests"),
            .done(nil), .ended("Stopped"), .starting, .paused, .interrupted,
            .notStarted(LaunchFailure(output: [], resuming: false)), .exited(1), .exited(0)
        ]
        let sessions = statuses.map { example($0) } + [example(.yourTurn, ongoing: true)]
        return Dictionary(uniqueKeysWithValues: sessions.map { ($0.statusKind, $0) })
    }()

    private static func example(_ status: SessionStatus, ongoing: Bool = false) -> AgentSession {
        let preset = TaskTemplate(name: ongoing ? "Chat" : "Task", symbol: ongoing ? "bubble.left.and.bubble.right" : "checklist",
                                  sessionMode: ongoing ? .ongoing : .task)
        let session = AgentSession(task: "Review the release notes", agent: .codex, project: .none,
                                   directory: URL(fileURLWithPath: "/example"), taskType: TaskType(template: preset))
        session.status = status
        session.isRunning = !status.isFinished && status != .paused && status != .interrupted
        if status == .working {
            session.chunks = [Chunk(id: 1, title: "Read the notes", status: .done),
                              Chunk(id: 2, title: "Check links", status: .inProgress)]
        }
        return session
    }
}
