import SwiftUI

struct AgentBadge: View {
    let agent: AgentKind
    var detail: String?

    /// Neutral, so it stays out of the status palette; the logo and name tell providers apart.
    var body: some View {
        HStack(spacing: 5) {
            ProviderIcon(agent: agent, size: 12)
            Text(agent.displayName).scaledFont(.caption.weight(.semibold))
            if let detail {
                Text(detail).scaledFont(.caption2).foregroundStyle(.secondary)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.primary.opacity(0.08), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([agent.displayName, detail].compactMap { $0 }.joined(separator: ", "))
    }
}

/// The provider's monochrome mark, tinted by the surrounding foreground style.
struct ProviderIcon: View {
    let agent: AgentKind
    var size: CGFloat = 24

    private static let images: [AgentKind: NSImage] = Dictionary(uniqueKeysWithValues: AgentKind.allCases.map { agent in
        let file = agent == .claude ? ("ClaudeIcon", "png") : ("CodexIcon", "svg")
        return (agent, Bundle.module.url(forResource: file.0, withExtension: file.1).flatMap(NSImage.init(contentsOf:)) ?? NSImage())
    })

    var body: some View {
        Image(nsImage: Self.images[agent] ?? NSImage())
            .renderingMode(.template)
            .resizable().scaledToFit().frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct BranchLabel: View {
    let worktree: Worktree
    var isRemoved = false

    var body: some View {
        Label(worktree.branch, systemImage: "arrow.triangle.branch")
            .scaledFont(.caption)
            .foregroundStyle(.secondary)
            .strikethrough(isRemoved)
            .lineLimit(1)
            .help(isRemoved ? "Worktree deleted; the branch is kept." : worktree.path)
    }
}

struct StatusPill: View {
    @Environment(\.statusPalette) private var palette
    let status: StatusKind
    var showsWorkingDots = false

    var body: some View {
        StatusLabel(status: status, showsWorkingDots: showsWorkingDots)
            .scaledFont(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(palette.color(status).opacity(0.15), in: Capsule())
    }
}

struct StatusLabel: View {
    let status: StatusKind
    let showsWorkingDots: Bool

    var body: some View {
        HStack(spacing: 6) {
            StatusDot(status: status)
            HStack(spacing: 0) {
                Text(status.label)
                if showsWorkingDots && status == .working {
                    WorkingDots().accessibilityHidden(true)
                }
            }
        }
    }
}

struct WorkingDots: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    private static let interval: TimeInterval = 0.5

    var body: some View {
        let dots = Text(verbatim: "...")
        if reduceMotion {
            dots
        } else {
            dots.hidden().overlay(alignment: .leading) {
                TimelineView(.periodic(from: start, by: Self.interval)) { context in
                    Text(verbatim: Self.dots(after: context.date.timeIntervalSince(start)))
                }
            }
        }
    }

    static func dots(after elapsed: TimeInterval) -> String {
        let tick = Int(max(0, elapsed) / interval)
        return String(repeating: ".", count: tick % 4)
    }
}

struct StatusDot: View {
    @Environment(\.statusPalette) private var palette
    let status: StatusKind

    var body: some View {
        Circle()
            .fill(palette.color(status))
            .overlay(Circle().stroke(.primary.opacity(0.3), lineWidth: 0.5))
            .frame(width: 8, height: 8)
            .help(status.label)
    }
}

extension AgentSession {
    var archiveActionTitle: String {
        if isMarkedFinished { return "Move to Queue" }
        return "Mark as finished"
    }

    var archiveActionSymbol: String {
        if isMarkedFinished { return "arrow.uturn.backward" }
        return "checkmark.circle"
    }
}

struct StartupProgressView: View {
    let steps: [Chunk]
    var isCompact = false

    private var visibleSteps: [Chunk] {
        if isCompact { return steps.last(where: { $0.status == .inProgress }).map { [$0] } ?? [] }
        return steps
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(visibleSteps) { step in
                HStack(spacing: 8) {
                    if step.status == .inProgress {
                        ProgressView().controlSize(.mini).scaledFrame(width: 14)
                    } else {
                        Image(systemName: step.status.symbol).foregroundStyle(step.status.color).scaledFrame(width: 14)
                    }
                    Text(step.title)
                        .foregroundStyle(step.status == .inProgress ? .primary : .secondary)
                        .lineLimit(1)
                        .help(step.title)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .scaledFont(isCompact ? .caption : .callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ChunkStrip: View {
    enum Style { case compact, expanded }

    let chunks: [Chunk]
    let style: Style
    /// An agent that isn't running won't post a plan, so don't say we're waiting for one.
    var isRunning = true
    @Environment(\.textScale) private var textScale

    var body: some View {
        if chunks.isEmpty {
            Text(isRunning ? "Waiting for the agent's plan…" : "No plan")
                .scaledFont(.caption)
                .foregroundStyle(.secondary)
        } else if style == .compact {
            HStack(spacing: 4) {
                ForEach(chunks) { chunk in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(chunk.status.color.opacity(chunk.status == .pending ? 0.3 : 0.9))
                        .frame(height: 8)
                        .help("\(chunk.id). \(chunk.title)")
                }
            }
        } else {
            ChunkGridLayout(scale: textScale) {
                ForEach(chunks) { chunk in ChunkBox(chunk: chunk) }
            }
        }
    }
}

/// The steps as a short checklist, each coloured by its status, for cards.
struct ChunkList: View {
    let chunks: [Chunk]
    let limit: Int

    /// An overflowing list gives its last row to the count, so it never grows past `limit` rows.
    private var shown: Int { chunks.count > limit ? limit - 1 : limit }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(chunks.prefix(shown)) { chunk in
                Label {
                    Text(chunk.title)
                        .foregroundStyle(chunk.status == .pending ? .secondary : .primary)
                } icon: {
                    Image(systemName: chunk.status.symbol).foregroundStyle(chunk.status.color)
                }
                .scaledFont(.callout)
                .lineLimit(1)
            }
            if chunks.count > limit {
                Label("\(chunks.count - shown) more steps", systemImage: "ellipsis.circle")
                    .scaledFont(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct ChunkBox: View {
    let chunk: Chunk
    @State private var showingDetails = false

    var body: some View {
        Button { showingDetails.toggle() } label: {
            ChunkHeading(chunk: chunk, titleLineLimit: 2)
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 12)
                .scaledFrame(maxWidth: .infinity, minHeight: ChunkGridLayout.cardHeight, maxHeight: ChunkGridLayout.cardHeight,
                             alignment: .leading)
                .background(chunk.status.color.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(chunk.status.color.opacity(0.5)))
                .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Step \(chunk.id): \(chunk.title), \(chunk.status.label)")
        .accessibilityHint("Show step details")
        .help("Show step details")
        .popover(isPresented: $showingDetails) { ChunkDetails(chunk: chunk) }
    }
}

struct ChunkDetails: View {
    let chunk: Chunk

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                ChunkHeading(chunk: chunk)
                if let note = chunk.note, !note.isEmpty {
                    Text(note).scaledFont(.callout).foregroundStyle(.secondary)
                } else {
                    Text("No details yet.").scaledFont(.callout).foregroundStyle(.secondary)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
        .frame(width: 340)
        .frame(maxHeight: 320)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ChunkHeading: View {
    let chunk: Chunk
    var titleLineLimit: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Label("Step \(chunk.id) · \(chunk.status.label)", systemImage: chunk.status.symbol)
                .scaledFont(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .foregroundStyle(chunk.status.color)
            Text(chunk.title)
                .scaledFont(.headline)
                .foregroundStyle(.primary)
                .lineLimit(titleLineLimit)
        }
    }
}

extension ChunkStatus {
    var label: String {
        switch self {
        case .pending: "Pending"
        case .inProgress: "In progress"
        case .done: "Done"
        case .blocked: "Blocked"
        }
    }

    var color: Color {
        switch self {
        case .pending: .gray
        case .inProgress: AgenticiousStyle.lime
        case .done: .green
        case .blocked: .orange
        }
    }

    var symbol: String {
        switch self {
        case .pending: "circle"
        case .inProgress: "circle.lefthalf.filled"
        case .done: "checkmark.circle.fill"
        case .blocked: "exclamationmark.circle.fill"
        }
    }
}

struct UsageBar: View {
    @EnvironmentObject private var usage: UsageMonitor
    @EnvironmentObject private var clients: AgentClients
    var isStacked = false

    var body: some View {
        Group {
            if isStacked {
                VStack(alignment: .leading, spacing: 6) { vendors }
            } else {
                // As tall as the tallest badge, which every badge then fills: Codex's model quotas take two lines.
                HStack(spacing: 10) { vendors }.fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var vendors: some View {
        if clients.isEnabled(.claude), let claude = usage.claudeReading {
            vendor("Claude", claude.limits, source: "Read \(claude.takenAt.formatted(.relative(presentation: .named))) " +
                "from the status line of a Claude agent started here.")
        } else if clients.isEnabled(.claude), let tokens = usage.claudeTokensToday {
            Text("Claude today: \(tokens.formatted(.number.notation(.compactName))) tok")
                .scaledFont(.caption)
                .help("Input + output + cache-write tokens since midnight, read from ~/.claude/projects. " +
                    "Your session and weekly limits show up here once a Claude agent started from Agenticious replies.")
        }

        if clients.isEnabled(.codex), !usage.codexLimits.isEmpty || usage.codexModelQuotas?.quotas.isEmpty == false {
            vendor("Codex", usage.codexLimits.account, source: "Read from Codex's latest session logs.") {
                ForEach(usage.codexModelQuotas?.quotas ?? []) { quota in
                    Divider().frame(height: 22)
                    CodexModelQuotaStatus(quota: quota, checkedAt: usage.codexModelQuotas?.checkedAt,
                                          isStale: usage.codexModelQuotasStale)
                }
                ForEach(usage.codexLimits.models, id: \.name) { model in
                    Divider().frame(height: 22)
                    Text(model.name)
                        .scaledFont(.caption2.weight(.semibold))
                        .help("\(model.name) has its own limit, separate from the rest of Codex.")
                    ForEach(model.limits, id: \.windowMinutes) {
                        LimitGauge(limit: $0, source: "Read from the latest Codex session that used \(model.name).")
                    }
                }
            }
        }
    }

    private func vendor(_ name: String, _ limits: [UsageLimit], source: String,
                        @ViewBuilder extra: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 8) {
            Text(name)
                .scaledFont(.caption.weight(.semibold))
            ForEach(limits, id: \.windowMinutes) { LimitGauge(limit: $0, source: source) }
            extra()
        }
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxHeight: isStacked ? nil : .infinity)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AgenticiousStyle.violet.opacity(0.25)))
    }
}

struct CodexModelQuotaStatus: View {
    let quota: CodexModelQuota
    let checkedAt: Date?
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(quota.name).scaledFont(.caption2.weight(.semibold))
            Label(isStale ? "Last reported: \(quota.status)" : quota.status,
                  systemImage: isStale ? "clock" : quota.available ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .scaledFont(.system(size: 10))
                .foregroundStyle(isStale ? Color.secondary : quota.available ? AgenticiousStyle.lime : .orange)
            if !quota.available, let availableAt = quota.availableAt {
                Text("Resets \(availableAt.formatted(.relative(presentation: .named)))")
                    .scaledFont(.system(size: 10))
            }
        }
        .fixedSize()
        .help(helpText)
    }

    private var helpText: String {
        var lines = ["Model-specific quota status. Codex reports availability rather than a percentage."]
        if isStale { lines.append("The latest refresh failed; showing the last reported status.") }
        if let checkedAt { lines.append("Checked \(checkedAt.formatted(.relative(presentation: .named))).") }
        if let availableAt = quota.availableAt {
            lines.append("Available again \(availableAt.formatted(date: .abbreviated, time: .shortened)).")
        }
        return lines.joined(separator: "\n")
    }
}

struct UsageProgressBar: View {
    let usedPercent: Double

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule().fill(AgenticiousStyle.usageColor(usedPercent: usedPercent))
                    .frame(width: geometry.size.width * min(max(usedPercent, 0), 100) / 100)
            }
        }
        .frame(height: 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Usage")
        .accessibilityValue("\(Int(usedPercent.rounded())) percent used")
    }
}

private struct LimitGauge: View {
    let limit: UsageLimit
    let source: String

    var body: some View {
        let percent = limit.currentPercent

        VStack(alignment: .leading, spacing: 2) {
            Text("\(limit.windowLabel) \(Int(percent.rounded()))%")
                .scaledFont(.system(size: 10))
                .monospacedDigit().lineLimit(1)
            UsageProgressBar(usedPercent: percent)
                .frame(width: 62)
        }
        .help([resetText, source].compactMap { $0 }.joined(separator: "\n"))
    }

    private var resetText: String? {
        guard let resetsAt = limit.resetsAt else { return nil }
        if limit.hasReset { return "Reset \(resetsAt.formatted(.relative(presentation: .named))), so it's back to 0%." }

        let relative = resetsAt.formatted(.relative(presentation: .named))
        return "Resets \(relative) (\(resetsAt.formatted(date: .abbreviated, time: .shortened)))."
    }
}

struct PullRequestLinks: View {
    let references: [PullRequestReference]
    @State private var isExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isExpanded {
                PullRequestFlowLayout {
                    ForEach(references) { reference in
                        link(reference)
                    }
                }
                toggle
            } else {
                ViewThatFits(in: .horizontal) {
                    ForEach((0...references.count).reversed(), id: \.self) { count in
                        HStack(spacing: 8) {
                            ForEach(references.prefix(count)) { reference in
                                link(reference)
                            }
                            if count < references.count { toggle }
                        }.fixedSize()
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var toggle: some View {
        Button(isExpanded ? "Show less" : "See all (\(references.count))",
               systemImage: isExpanded ? "chevron.up" : "chevron.down") {
            isExpanded.toggle()
        }
        .buttonStyle(PillButtonStyle(tint: AgenticiousStyle.violet))
    }

    private func link(_ reference: PullRequestReference) -> some View {
        Link(destination: reference.url) {
            Label(reference.label, systemImage: "arrow.triangle.pull")
                .scaledFont(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(AgenticiousStyle.violet.opacity(0.12), in: Capsule())
        }
        .foregroundStyle(AgenticiousStyle.violet)
        .help(reference.url.absoluteString)
        .linkCursor()
    }
}

private struct PullRequestFlowLayout: Layout {
    private let spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = arrangement(width: bounds.width, subviews: subviews)
        for (subview, frame) in zip(subviews, layout.frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrangement(width: CGFloat, subviews: Subviews) -> (size: CGSize, frames: [CGRect]) {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let ideal = subview.sizeThatFits(.unspecified)
            let size = subview.sizeThatFits(ProposedViewSize(width: min(ideal.width, width), height: nil))
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: frames.map(\.maxX).max() ?? 0, height: y + rowHeight), frames)
    }
}

struct ControlRoomBar: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        HStack(spacing: 12) {
            ViewThatFits(in: .horizontal) {
                content(showsTitle: true)
                content(showsTitle: false)
                content(showsTitle: false, stacksUsage: true)
                ScrollView(.horizontal) { UsageBar(isStacked: true) }.scrollIndicators(.never)
            }
            HStack(spacing: 10) {
                ProviderStatusButton()
                Button { store.selection = .settings } label: {
                    Label("Settings", systemImage: "gearshape").foregroundStyle(AgenticiousStyle.violet)
                }
                .help("Settings (⌘,)")
            }
            .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            .labelStyle(.iconOnly)
            .fixedSize()
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .background(AgenticiousStyle.ink)
        .overlay(alignment: .bottom) { Rectangle().fill(AgenticiousStyle.violet.opacity(0.25)).frame(height: 1) }
    }

    private func content(showsTitle: Bool, stacksUsage: Bool = false) -> some View {
        HStack(spacing: 12) {
            if showsTitle {
                Text("CONTROL ROOM").scaledFont(.system(size: 10, weight: .bold, design: .monospaced))
                    .tracking(1).foregroundStyle(AgenticiousStyle.violet)
            }
            Spacer(minLength: showsTitle ? 8 : 0)
            UsageBar(isStacked: stacksUsage)
        }
    }
}

struct AgentCounters: View {
    @Environment(\.statusPalette) private var palette
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        HStack(spacing: 6) {
            DashboardMetric(title: "AGENTS", value: store.visibleSessions.count, color: .primary)
                .help("Agents in the sidebar, excluding history")
            DashboardMetric(title: "WORKING", value: store.workingCount, color: palette.foreground(.working))
                .help("Agents starting or actively working; idle and waiting agents are excluded")
            DashboardMetric(title: "NEEDS YOU", value: store.attentionCount, color: palette.foreground(.needsYou))
                .help("Agents blocked on your input or approval")
        }
        .frame(maxWidth: .infinity)
    }
}

struct TaskPresetLabel: View {
    let type: TaskType
    var size = TaskHeading.Size.regular

    var body: some View {
        Text(verbatim: type.name.uppercased())
            .scaledFont(.system(size: size == .compact ? 10 : size == .large ? 12 : 11, weight: .semibold))
            .tracking(0.7)
            .foregroundStyle(AgenticiousStyle.violet)
            .lineLimit(1)
            .help(type.name)
    }
}

struct TaskHeading: View {
    enum Size { case compact, regular, large }

    let type: TaskType?
    let title: String
    let details: String
    var size = Size.regular
    var rename: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: spacing) {
            if let type { TaskTypeIcon(type: type, size: size).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: size == .large ? 6 : 4) {
                if let type { TaskPresetLabel(type: type, size: size) }
                HStack(alignment: .firstTextBaseline) {
                    if let rename {
                        heading.onTapGesture(count: 2, perform: rename)
                        Button("Rename", systemImage: "pencil", action: rename)
                            .labelStyle(.iconOnly)
                            .buttonStyle(.plain)
                            .foregroundStyle(AgenticiousStyle.violet)
                            .help("Rename this run")
                    } else {
                        heading
                    }
                }
                if !details.isEmpty {
                    if size == .large {
                        SessionTaskDetails(details: details).textSelection(.enabled)
                    } else {
                        Text(verbatim: details)
                            .scaledFont(size == .compact ? .system(size: 11) : .callout)
                            .foregroundStyle(.secondary)
                            .lineLimit(size == .compact ? 2 : 3)
                            .help(details)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .multilineTextAlignment(.leading)
    }

    private var heading: some View {
        Text(verbatim: title)
            .scaledFont(titleFont)
            .foregroundStyle(.primary)
            .lineLimit(size == .large ? nil : 3)
            .help(title)
    }

    private var spacing: CGFloat {
        switch size {
        case .compact: 8
        case .regular: 10
        case .large: 14
        }
    }

    private var titleFont: ScaledFont {
        switch size {
        case .compact: .system(size: 13, weight: .semibold)
        case .regular: .title3.weight(.semibold)
        case .large: .system(size: 26, weight: .bold)
        }
    }
}

private struct SessionTaskDetails: View {
    let details: String
    @State private var isExpanded = false
    @State private var previewHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(details)
                .foregroundStyle(.secondary)
                .lineLimit(isExpanded ? nil : 2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if contentHeight > previewHeight {
                Button(isExpanded ? "Show less" : "Show more") { isExpanded.toggle() }
                    .buttonStyle(.plain)
                    .foregroundStyle(AgenticiousStyle.violet)
                    .fixedSize()
                    .linkCursor()
            }
        }
        .background {
            // Measure at the full width so the button never causes its own overflow.
            ZStack {
                Text(details).lineLimit(2)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { previewHeight = $0 }
                Text(details).lineLimit(3)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
        }
        .scaledFont(.callout)
    }
}

struct TaskTypeIcon: View {
    let type: TaskType
    var size = TaskHeading.Size.regular

    var body: some View {
        let isLarge = size == .large
        Image(systemName: NSImage(systemSymbolName: type.symbol, accessibilityDescription: nil) == nil ? "sparkles" : type.symbol)
            .scaledFont(.system(size: isLarge ? 20 : 13, weight: .semibold))
            .foregroundStyle(AgenticiousStyle.violet)
            .scaledFrame(width: isLarge ? 40 : 26, height: isLarge ? 40 : 26)
            .background(AgenticiousStyle.violet.opacity(0.12), in: RoundedRectangle(cornerRadius: isLarge ? 10 : 7))
            .help(type.name)
            .accessibilityLabel(type.name)
    }
}

/// Grays a card out while the app works on its agent in the background, with a spinner saying what it's doing.
struct BackgroundTaskOverlay: ViewModifier {
    let task: String?
    var isCompact = false

    func body(content: Content) -> some View {
        content
            .saturation(task == nil ? 1 : 0)
            .opacity(task == nil ? 1 : 0.45)
            .overlay {
                if let task { BackgroundTaskLabel(task: task, isCompact: isCompact) }
            }
            .animation(.easeInOut(duration: 0.2), value: task)
    }
}

struct BackgroundTaskLabel: View {
    let task: String
    var isCompact = false

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(task).scaledFont(isCompact ? .caption.weight(.semibold) : .callout.weight(.semibold))
        }
        .padding(.horizontal, isCompact ? 10 : 14).padding(.vertical, isCompact ? 6 : 8)
        .background(AgenticiousStyle.panel, in: Capsule())
        .overlay(Capsule().stroke(AgenticiousStyle.violet.opacity(0.4)))
        .accessibilityElement(children: .combine)
    }
}

extension View {
    func backgroundTask(_ task: String?, isCompact: Bool = false) -> some View {
        modifier(BackgroundTaskOverlay(task: task, isCompact: isCompact))
    }
}

extension View {
    func onHeightChange(_ update: @escaping (CGFloat) -> Void) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { update(proxy.size.height) }
                    .onChange(of: proxy.size.height) { _, height in update(height) }
            }
        }
    }
}

extension View {
    /// A tooltip in the app's own style, larger than the system's. It appears after the pointer rests on the view for
    /// a moment. Use it instead of `.help` where the system's small text is hard to read.
    /// It is drawn in a small window of its own, so a sidebar's edge or the row below can't cut it off.
    func tooltip(_ text: String) -> some View {
        modifier(Tooltip(text: text))
    }
}

private struct Tooltip: ViewModifier {
    let text: String
    @Environment(\.textScale) private var scale
    @State private var isHovered = false
    @State private var isShown = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                isHovered = hovering
                guard hovering else { return isShown = false }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    if isHovered { isShown = true }
                }
            }
            // A click starts whatever the view does; the tooltip shouldn't sit on top of it.
            .simultaneousGesture(TapGesture().onEnded { isHovered = false; isShown = false })
            .background(TooltipAnchor(text: text, isShown: isShown, scale: scale) { isShown = false })
            .onDisappear { isHovered = false; isShown = false }
    }
}

/// Shows and hides the tooltip's window, placed against the view it is the background of.
private struct TooltipAnchor: NSViewRepresentable {
    let text: String
    let isShown: Bool
    let scale: CGFloat
    let onHide: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = AnchorView()
        view.tooltip = context.coordinator
        return view
    }

    func makeCoordinator() -> TooltipWindow { TooltipWindow() }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.onHide = onHide
        if isShown {
            context.coordinator.show(text, scale: scale, at: view)
        } else {
            context.coordinator.hide()
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: TooltipWindow) { coordinator.hide() }
}

/// Rows above can grow or shrink under a still pointer; the tooltip goes rather than point at the wrong row.
private final class AnchorView: NSView {
    weak var tooltip: TooltipWindow?

    override func setFrameOrigin(_ origin: NSPoint) {
        if origin != frame.origin { tooltip?.dismissLater() }
        super.setFrameOrigin(origin)
    }

    override func setFrameSize(_ size: NSSize) {
        if size != frame.size { tooltip?.dismissLater() }
        super.setFrameSize(size)
    }
}

private struct TooltipLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .scaledFont(.system(size: 13, weight: .medium))
            .foregroundStyle(.primary)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AgenticiousStyle.lime.opacity(0.5)))
            .fixedSize()
    }
}

final class TooltipWindow {
    static let gap: CGFloat = 6
    var onHide: () -> Void = {}
    private var panel: NSPanel?
    private var observers: [NSObjectProtocol] = []

    func show(_ text: String, scale: CGFloat, at view: NSView) {
        guard panel == nil, let window = view.window else { return }
        // The pointer may have rested there while ⌘N opened Summon or the user switched apps: nothing would close it then.
        guard NSApp.isActive, window.isKeyWindow, window.attachedSheet == nil else { return dismissLater() }
        let anchor = window.convertToScreen(view.convert(view.bounds, to: nil))
        // The display the view is on, which isn't always the window's when the window spans two.
        let center = CGPoint(x: anchor.midX, y: anchor.midY)
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(center) }) ?? window.screen ?? NSScreen.main
        else { return }
        let hosting = NSHostingView(rootView: TooltipLabel(text: text).environment(\.textScale, scale))
        let size = hosting.fittingSize
        let frame = Self.frame(of: size, for: anchor, within: screen.visibleFrame)

        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.appearance = window.effectiveAppearance
        panel.contentView = hosting
        window.addChildWindow(panel, ordered: .above)
        panel.invalidateShadow()
        self.panel = panel

        // Another window taking over, or the app going to the background, ends the hover without an exit event.
        let notifications = NotificationCenter.default
        observers = [
            notifications.addObserver(forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in self?.dismiss() },
            notifications.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in self?.dismiss() },
        ]
    }

    func hide() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        self.panel = nil
    }

    private func dismiss() {
        hide()
        onHide()
    }

    /// For calls made while SwiftUI is updating or laying out views, where changing its state isn't allowed.
    func dismissLater() {
        DispatchQueue.main.async { [weak self] in self?.dismiss() }
    }

    /// Centered below the view, or above it when the screen ends first, and always fully on screen.
    static func frame(of size: CGSize, for anchor: CGRect, within screen: CGRect) -> CGRect {
        var origin = CGPoint(x: anchor.midX - size.width / 2, y: anchor.minY - gap - size.height)
        if origin.y < screen.minY { origin.y = anchor.maxY + gap }
        origin.x = min(max(origin.x, screen.minX + gap), screen.maxX - gap - size.width)
        origin.y = min(max(origin.y, screen.minY), screen.maxY - size.height)
        return CGRect(origin: origin, size: size)
    }
}
