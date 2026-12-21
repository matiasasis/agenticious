import AppKit
import SwiftUI

struct ActivityView: View {
    @ObservedObject var session: AgentSession
    let openTerminal: () -> Void
    @State private var entries: [ActivityEntry] = []
    @State private var notice: String?
    @State private var loadedSession: UUID?
    @State private var followLatest = true
    @State private var showTools = false
    @Environment(\.textScale) private var textScale

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No activity yet", systemImage: "text.bubble").scaledFont(.largeTitle.bold())
        } description: {
            Text("Messages and tool calls appear here when the provider writes them to this session’s log.").scaledFont(.body)
        }
    }

    private var visibleEntries: [ActivityEntry] {
        session.isOngoing && !showTools ? entries.filter { $0.kind != .tool } : entries
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(session.isOngoing ? "Conversation" : "Live activity", systemImage: session.isOngoing ? "bubble.left.and.bubble.right" : "waveform.path")
                    .scaledFont(.caption.weight(.semibold)).foregroundStyle(AgenticiousStyle.violet)
                Spacer()
                if session.isOngoing { Toggle("Show tool calls", isOn: $showTools).toggleStyle(.checkbox).scaledFont(.caption) }
                Toggle("Follow latest", isOn: $followLatest).toggleStyle(.checkbox).scaledFont(.caption)
                Button("Respond in terminal", action: openTerminal).buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
            }.padding(12)
            if StartupProblemCard.shows(for: session) {
                HugUpTo(limit: 460) {
                    ScrollView {
                        StartupProblemCard(session: session, openTerminal: openTerminal).padding(.horizontal, 20).padding(.bottom, 12)
                    }
                }
                .layoutPriority(1)
            }
            if let front = session.pendingPermissions.first {
                // Sizes itself: its buttons stay pinned while the request has room, and it scrolls whole in a short pane.
                PermissionCard(session: session, request: front.request, waiting: session.pendingPermissions.count - 1,
                               openTerminal: openTerminal)
                    // A new card for each request: a note typed for one, or a click armed for it, never carries to the next.
                    .id(front.id)
                    .padding(.horizontal, 20).padding(.bottom, 12)
                    .layoutPriority(1)
            }
            if let question = session.pendingQuestion {
                // Its own height while there is room; in a short pane it shrinks and scrolls, so every option and
                // Send answers stay within reach.
                HugUpTo(limit: 460) {
                    ScrollView {
                        QuestionCard(session: session, questions: question.questions, openTerminal: openTerminal)
                            .id(question.toolUseID)
                            .padding(.horizontal, 20).padding(.bottom, 12)
                    }
                }
                .layoutPriority(1)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        if let notice { Text(notice).scaledFont(.caption).foregroundStyle(.secondary) }
                        if session.isOngoing {
                            ActivityCard(entry: ActivityEntry(id: "opening-question", kind: .userMessage, title: "Your message",
                                                             body: session.displayedTaskType.details(for: session.task)),
                                         agent: session.agent)
                        }
                        let lastRefusal = visibleEntries.last(where: \.modelUnavailable)?.id
                        ForEach(visibleEntries) { entry in
                            ActivityCard(entry: entry, agent: session.agent, isRunning: session.isRunning)
                            if entry.id == lastRefusal { ModelUnavailableNote(agent: session.agent) }
                        }
                        if session.isWorking && loadedSession == session.id { ReplyingIndicator(agent: session.agent) }
                        Color.clear.frame(height: 1).id("latest")
                    }.padding(20)
                }
                .overlay {
                    if loadedSession != session.id {
                        BackgroundTaskLabel(task: "Loading activity…")
                    } else if entries.isEmpty && !session.isOngoing {
                        // The notice line sits at the top of the same pane: keep the empty state clear of it.
                        let clearance: CGFloat = notice == nil ? 0 : 20 * textScale
                        ViewThatFits(in: .vertical) {
                            emptyState.padding(.vertical, clearance)
                            emptyState.padding(.top, clearance)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                    }
                }
                .onChange(of: entries) { _, _ in if followLatest { proxy.scrollTo("latest", anchor: .bottom) } }
                .onChange(of: session.isWorking) { _, _ in if followLatest { proxy.scrollTo("latest", anchor: .bottom) } }
            }
            if session.canReplyInline || (session.isOngoing && session.isRunning && !session.isMarkedFinished
                                          && session.pendingQuestion == nil && session.pendingPermissions.isEmpty) {
                ReplyComposer(session: session).id(session.id)
            }
        }
        .background(AgenticiousStyle.ink)
        .task(id: "\(session.id)-\(session.isMarkedFinished)") {
            if loadedSession != session.id {
                entries = []
                notice = nil
            }
            var cached: URL?
            var stamp: TranscriptStamp?
            var previousID = session.conversationID
            while !Task.isCancelled {
                let agent = session.agent
                let id = session.id
                let conversation = session.conversationID
                if previousID != conversation { cached = nil; stamp = nil; previousID = conversation }
                let result = await ActivityTranscript.readForDisplay(session: session, cached: cached, stamp: stamp)
                guard !Task.isCancelled else { return }
                guard session.conversationID == conversation else { continue }
                cached = result.url
                stamp = result.stamp
                if !result.isUnchanged {
                    entries = result.entries
                    notice = result.notice
                    if agent == .codex, session.contextUsage != result.contextUsage {
                        session.contextUsage = result.contextUsage
                    }
                }
                loadedSession = id
                if session.conversationID == nil, let conversation = result.conversationID {
                    session.objectWillChange.send()
                    session.conversationID = conversation
                    previousID = conversation
                }
                if session.isMarkedFinished { return }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }
}

struct ActivityCard: View {
    let entry: ActivityEntry
    let agent: AgentKind
    var isRunning = false
    @State private var expanded = false
    @State private var expandedInput = false

    private var color: Color {
        switch entry.state {
        case .failed: .orange
        case .running: isRunning ? AgenticiousStyle.lime : .secondary
        case .completed: AgenticiousStyle.lime
        case .unknown: AgenticiousStyle.violet
        }
    }

    private var stateLabel: String {
        switch entry.state {
        case .failed: "Failed"
        case .running: isRunning ? "Awaiting result" : "No result recorded"
        case .completed: "Completed"
        case .unknown: "Output received"
        }
    }

    @ViewBuilder private var icon: some View {
        switch entry.kind {
        case .tool: Image(systemName: "terminal")
        case .userMessage: Image(systemName: "person.crop.circle.fill")
        case .message: ProviderIcon(agent: agent, size: 14)
        case .error: Image(systemName: "exclamationmark.triangle.fill")
        case .compaction: Image(systemName: "rectangle.compress.vertical")
        }
    }

    private var accent: Color {
        switch entry.kind {
        case .message: AgenticiousStyle.lime
        case .error: AgenticiousStyle.coral
        case .tool, .userMessage, .compaction: AgenticiousStyle.violet
        }
    }

    private var fill: Color { entry.kind == .userMessage ? AgenticiousStyle.violet.opacity(0.2) : AgenticiousStyle.panel }

    private var border: Color {
        if entry.state == .failed { return .orange.opacity(0.5) }
        switch entry.kind {
        case .tool, .compaction: return AgenticiousStyle.violet.opacity(0.2)
        case .userMessage: return AgenticiousStyle.violet.opacity(0.55)
        case .message: return AgenticiousStyle.lime.opacity(0.3)
        case .error: return AgenticiousStyle.coral.opacity(0.5)
        }
    }

    var body: some View {
        if entry.kind == .compaction {
            CompactionDivider(entry: entry, agent: agent)
        } else if entry.kind == .userMessage {
            VStack(alignment: .leading, spacing: 8) {
                if let question = entry.inReplyTo {
                    AttentionLabel(reason: question, symbol: "hand.raised.fill", kind: .needsYou)
                        .textSelection(.enabled)
                }
                TrailingBubbleLayout(maxWidth: 620, leadingInset: 80) { card }
            }
        } else {
            card
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                icon.foregroundStyle(accent)
                Text(entry.displayTitle).scaledFont(.callout.weight(.semibold)).foregroundStyle([.message, .error].contains(entry.kind) ? accent : .primary)
                if entry.kind == .tool {
                    Spacer()
                    Text(stateLabel).scaledFont(.caption.weight(.semibold)).foregroundStyle(color)
                }
            }
            if let directory = entry.directory {
                Label(directory, systemImage: "folder").scaledFont(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if entry.kind != .tool {
                ActivityMarkdown(text: entry.body)
            } else {
                HStack(alignment: .top) {
                    Text(entry.body).scaledFont(.system(size: 12, design: .monospaced)).foregroundStyle(AgenticiousStyle.lime)
                        .textSelection(.enabled).lineLimit(expandedInput ? nil : 10).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Copy command or input", systemImage: "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(entry.body, forType: .string)
                    }.labelStyle(.iconOnly).buttonStyle(.plain).help("Copy command or input")
                }.padding(12).background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 10))
                if entry.body.count > 500 || entry.body.components(separatedBy: .newlines).count > 10 {
                    Button(expandedInput ? "Collapse input" : "Show full input") { expandedInput.toggle() }
                        .scaledFont(.caption).buttonStyle(.plain).foregroundStyle(AgenticiousStyle.violet)
                }
                if let file = entry.file, file.hasPrefix("/") {
                    Button { SafeLink.reveal(file) } label: { Label(file, systemImage: "doc.text") }
                        .buttonStyle(.plain).help("Show in Finder")
                        .scaledFont(.caption).foregroundStyle(AgenticiousStyle.violet).linkCursor()
                }
                if !entry.output.isEmpty {
                    DisclosureGroup(isExpanded: $expanded) {
                        Text(entry.output).scaledFont(.system(size: 11, design: .monospaced)).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                    } label: { Text("Output · \(entry.output.components(separatedBy: .newlines).count) lines").scaledFont(.caption) }
                    .tint(AgenticiousStyle.violet)
                }
            }
        }
        .padding(16).frame(maxWidth: entry.kind == .userMessage ? nil : .infinity, alignment: .leading)
        .background(fill, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(border))
        .onAppear { expanded = entry.state == .failed }
        .onChange(of: entry.state) { _, state in if state == .failed { expanded = true } }
    }
}

/// Marks where the agent summarized the earlier conversation to make room, with the summary one click away.
private struct CompactionDivider: View {
    let entry: ActivityEntry
    let agent: AgentKind
    @State private var expanded = false

    private var explanation: String {
        "The conversation got long, so \(agent.displayName) summarized the earlier part and continues from that summary."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                rule
                if entry.body.isEmpty {
                    pill.help(explanation + " \(agent.displayName) doesn’t save a readable copy of it.")
                } else {
                    Button { expanded.toggle() } label: { pill }
                        .buttonStyle(.plain).linkCursor()
                        .help(expanded ? "Hide the summary" : "Show the summary \(agent.displayName) continues from")
                        .accessibilityHint(expanded ? "Hides the summary" : "Shows the summary")
                }
                rule
            }
            if expanded {
                VStack(alignment: .leading, spacing: 12) {
                    Text(explanation).scaledFont(.caption).foregroundStyle(.secondary)
                    ActivityMarkdown(text: entry.body)
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(AgenticiousStyle.violet.opacity(0.2)))
            }
        }
    }

    private var pill: some View {
        HStack(spacing: 6) {
            Image(systemName: "rectangle.compress.vertical")
            Text(entry.displayTitle)
            if !entry.body.isEmpty { Image(systemName: expanded ? "chevron.up" : "chevron.down") }
        }
        .scaledFont(.caption.weight(.semibold)).foregroundStyle(.secondary)
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(AgenticiousStyle.panel, in: Capsule())
        .overlay(Capsule().stroke(AgenticiousStyle.violet.opacity(0.3)))
        .fixedSize()
    }

    private var rule: some View {
        Rectangle().fill(AgenticiousStyle.violet.opacity(0.25)).frame(height: 1).frame(maxWidth: .infinity)
    }
}

/// Stands in for the agent's next reply while it thinks, writes or runs tools.
private struct ReplyingIndicator: View {
    let agent: AgentKind

    var body: some View {
        HStack(spacing: 8) {
            ProviderIcon(agent: agent, size: 14).foregroundStyle(AgenticiousStyle.lime)
            ProgressView().controlSize(.small)
            Text("Thinking…").scaledFont(.callout.italic()).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AgenticiousStyle.lime.opacity(0.3)))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(agent.displayName) is working")
    }
}

/// Pins a bubble to the trailing edge, only as wide as its content and at most `maxWidth`.
private struct TrailingBubbleLayout: Layout {
    let maxWidth: CGFloat
    let leadingInset: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let bubble = bubbleSize(subviews, width: proposal.width)
        return CGSize(width: proposal.width ?? bubble.width + leadingInset, height: bubble.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let bubble = bubbleSize(subviews, width: bounds.width)
        subviews.first?.place(at: CGPoint(x: bounds.maxX, y: bounds.minY), anchor: .topTrailing, proposal: ProposedViewSize(bubble))
    }

    private func bubbleSize(_ subviews: Subviews, width: CGFloat?) -> CGSize {
        let available = width.map { min($0 - leadingInset, maxWidth) } ?? maxWidth
        return subviews.first?.sizeThatFits(ProposedViewSize(width: max(available, 0), height: nil)) ?? .zero
    }
}

private struct ActivityMarkdown: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(MarkdownBlocks.parse(text).enumerated()), id: \.offset) { _, block in
                switch block {
                case let .paragraph(text):
                    LinkedMarkdownText(text: text)
                case let .heading(level, text):
                    Text(inlineMarkdown(text)).scaledFont(headingFont(level)).textSelection(.enabled)
                        .padding(.top, level <= 2 ? 6 : 2)
                case let .list(items):
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .top, spacing: 6) {
                                Text(item.marker).scaledFont(.system(size: 13).monospacedDigit()).foregroundStyle(.secondary)
                                LinkedMarkdownText(text: item.text)
                            }.padding(.leading, CGFloat(min(item.depth, 6)) * 16)
                        }
                    }
                case let .quote(text):
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1.5).fill(AgenticiousStyle.violet.opacity(0.6)).frame(width: 3)
                        LinkedMarkdownText(text: text)
                    }.fixedSize(horizontal: false, vertical: true)
                case let .table(table):
                    MarkdownTableView(table: table)
                case let .code(code):
                    Text(code).scaledFont(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 10))
                case let .diagram(diagram):
                    ScrollView(.horizontal) {
                        // Menlo's box-drawing glyphs fill the line, so borders join up; SF Mono's leave gaps.
                        Text(diagram).scaledFont(.custom("Menlo", size: 12)).textSelection(.enabled)
                            .fixedSize().padding(.vertical, 2)
                    }
                case .rule:
                    Divider()
                }
            }
        }
    }

    private func headingFont(_ level: Int) -> ScaledFont {
        switch level {
        case 1: .system(size: 20, weight: .bold)
        case 2: .system(size: 17, weight: .semibold)
        case 3: .system(size: 15, weight: .semibold)
        default: .system(size: 13, weight: .semibold)
        }
    }
}

private struct MarkdownTableView: View {
    let table: MarkdownTable

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
            if !table.header.isEmpty {
                GridRow {
                    ForEach(Array(table.header.enumerated()), id: \.offset) { _, cell in self.cell(cell, weight: .semibold) }
                }
            }
            ForEach(Array(table.rows.enumerated()), id: \.offset) { index, row in
                if index > 0 || !table.header.isEmpty { Divider().gridCellUnsizedAxes(.horizontal) }
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { column, cell in
                        self.cell(cell).gridColumnAlignment(alignment(column))
                    }
                }
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.08)))
    }

    /// Wraps long cells onto more lines instead of truncating them.
    private func cell(_ text: String, weight: Font.Weight = .regular) -> some View {
        Text(inlineMarkdown(text)).scaledFont(.system(size: 13, weight: weight)).fixedSize(horizontal: false, vertical: true)
    }

    private func alignment(_ column: Int) -> HorizontalAlignment {
        switch table.alignments[column] {
        case .leading: .leading
        case .center: .center
        case .trailing: .trailing
        }
    }
}

/// Inline Markdown for SwiftUI `Text`, with links in the app's violet.
private func inlineMarkdown(_ text: String) -> AttributedString {
    var parsed = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
    for run in parsed.runs {
        guard let link = run.link else { continue }
        if SafeLink.opens(link) { parsed[run.range].foregroundColor = AgenticiousStyle.violet } else { parsed[run.range].link = nil }
    }
    return parsed
}

/// As tall as its content up to `limit`, and shorter when it is offered less.
struct HugUpTo: Layout {
    var limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let view = subviews.first else { return .zero }
        let ideal = view.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
        return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, limit, proposal.height ?? .infinity))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Under a model the provider refused: the CLI on this Mac is usually too old for it, so offer its update.
private struct ModelUnavailableNote: View {
    @EnvironmentObject private var updates: UpdateCenter
    let agent: AgentKind

    var body: some View {
        let release = updates.releases[agent]
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Label {
                Text(message(release))
            } icon: { Image(systemName: "arrow.down.circle") }
                .scaledFont(.callout).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let release, release.available {
                ToolUpdateButton(update: .provider(release))
            } else if release == nil {
                Button(updates.checking ? "Checking…" : "Check for updates") { updates.checkAll() }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                    .disabled(updates.checking || updates.installing != nil)
            }
        }
        .padding(14)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AgenticiousStyle.coral.opacity(0.35)))
        .task { if updates.releases[agent] == nil { await updates.checkProviders() } }
    }

    private func message(_ release: ProviderRelease?) -> String {
        if let error = updates.errors[agent] {
            return "\(agent.displayName) may need an update before it can use this model, but checking for one failed: \(error)"
        }
        guard let release else {
            return "This usually means \(agent.displayName) needs an update before it can use this model. Update it, then resume the agent or summon a new one."
        }
        if release.available {
            return "\(agent.displayName) \(release.installation.version) can't use this model yet, and \(release.latest) is available. Update, then resume the agent or summon a new one."
        }
        return "\(agent.displayName) \(release.installation.version) is the latest version. If this agent started on an older one, resume it or summon a new one; if it still can't use this model, choose another."
    }
}
