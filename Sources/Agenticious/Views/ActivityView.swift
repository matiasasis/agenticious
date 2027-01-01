import AppKit
import SwiftUI

struct ActivityView: View {
    @ObservedObject var session: AgentSession
    let openTerminal: () -> Void
    @State private var entries: [ActivityEntry] = []
    @State private var notice: String?
    @State private var loadedSession: UUID?
    @State private var followLatest = true
    @State private var follower = LatestFollower()
    @AppStorage(ConversationStyle.showsToolCallsKey) private var showTools = false
    @Environment(\.textScale) private var textScale

    private var emptyState: some View {
        ContentUnavailableView {
            Label(entries.isEmpty ? "No activity yet" : "No messages yet", systemImage: "text.bubble").scaledFont(.largeTitle.bold())
        } description: {
            Text(entries.isEmpty ? "The agent’s messages appear here when it writes them to this session’s log."
                 : "The agent hasn’t written a message yet. Turn on Show tool calls to see what it’s doing.").scaledFont(.body)
        }
    }

    static func conversation(_ entries: [ActivityEntry], showTools: Bool, question: String?) -> [ActivityEntry] {
        var visible = showTools ? entries : entries.filter { $0.kind != .tool }
        // The dashboard can hear the question before the provider writes it to the log.
        guard let question else { return visible }
        let turn = visible.reversed().prefix { $0.kind != .userMessage }
        if !turn.contains(where: { $0.kind == .question && $0.body == question }) {
            visible.append(.question(id: "pending", text: question))
        }
        return visible
    }

    var body: some View {
        let visibleEntries = Self.conversation(entries, showTools: showTools, question: session.inlineQuestion)
        VStack(spacing: 0) {
            HStack {
                Label(session.isOngoing ? "Conversation" : "Live activity", systemImage: session.isOngoing ? "bubble.left.and.bubble.right" : "waveform.path")
                    .scaledFont(.caption.weight(.semibold)).foregroundStyle(AgenticiousStyle.violet)
                Spacer()
                Toggle("Show tool calls", isOn: $showTools).toggleStyle(.checkbox).scaledFont(.caption)
                Toggle("Follow latest", isOn: $followLatest).toggleStyle(.checkbox).scaledFont(.caption)
                    .help("Stay at the newest message. Scroll up to read and the conversation keeps your place until you return to the end.")
                if !session.presentedStatus.requiresSignIn {
                    Button("Respond in terminal", action: openTerminal).buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                }
            }.padding(.horizontal, 12).padding(.vertical, 8)
            Divider()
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
                // Sizes itself: Send stays pinned under the questions, which scroll when they need more of the pane
                // than it can spare. The gap below stays outside the card, so a cut-off list never runs into the
                // conversation.
                QuestionCard(session: session, questions: question.questions, openTerminal: openTerminal)
                    .id(question.toolUseID)
                    .padding(.horizontal, 20).padding(.bottom, 12)
                    .layoutPriority(1)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if let notice { Text(notice).scaledFont(.caption).foregroundStyle(.secondary) }
                        if session.isOngoing {
                            ActivityCard(entry: ActivityEntry(id: "opening-question", kind: .userMessage, title: "Your message",
                                                             body: session.taskDetails),
                                         agent: session.agent)
                        }
                        let turnEnds = Self.turnEnds(visibleEntries, isWorking: session.isWorking)
                        let lastRefusal = visibleEntries.last(where: \.modelUnavailable)?.id
                        ForEach(visibleEntries) { entry in
                            ActivityCard(entry: entry, agent: session.agent, isRunning: session.isRunning,
                                         endsTurn: turnEnds.contains(entry.id), directory: session.directory)
                            if entry.id == lastRefusal { ModelUnavailableNote(agent: session.agent) }
                        }
                        if session.isWorking && loadedSession == session.id { ReplyingIndicator(agent: session.agent) }
                        Color.clear.frame(height: 1).id("latest")
                    }
                    .padding(20)
                    // Lines stay a comfortable length in a wide window.
                    .frame(maxWidth: 920 * textScale).frame(maxWidth: .infinity)
                    .background { UserScrollReader { follower.userScrolled(hiddenBelow: $0) } }
                }
                // The queue, a question or a taller reply box takes room from the conversation, which would hide its end.
                .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
                    if followLatest, follower.isAtLatest { proxy.scrollTo("latest", anchor: .bottom) }
                }
                .overlay {
                    if loadedSession != session.id {
                        BackgroundTaskLabel(task: "Loading activity…")
                    } else if visibleEntries.isEmpty && !session.isOngoing {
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
                .onChange(of: session.id) { _, _ in follower.reset() }
                .onChange(of: visibleEntries) { _, _ in if followLatest, follower.isAtLatest { proxy.scrollTo("latest", anchor: .bottom) } }
                .onChange(of: session.isWorking) { _, _ in if followLatest, follower.isAtLatest { proxy.scrollTo("latest", anchor: .bottom) } }
                .onChange(of: followLatest) { _, follows in
                    guard follows else { return }
                    follower.reset()
                    proxy.scrollTo("latest", anchor: .bottom)
                }
            }
            if session.showsReplyBox {
                ReplyComposer(session: session).id(session.id)
            } else if !session.queue.isEmpty {
                MessageQueueView(session: session)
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
                let started = ContinuousClock.now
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
                do { try await Task.sleep(for: Self.pause(hasLog: cached != nil, lastRead: .now - started)) } catch { return }
            }
        }
    }
}

struct ActivityCard: View {
    @Environment(\.statusPalette) private var palette
    let entry: ActivityEntry
    let agent: AgentKind
    var isRunning = false
    /// The agent's last words before it was your turn, which get a copy button.
    var endsTurn = false
    var directory: URL?
    @AppStorage(ConversationStyle.key) private var style = ConversationStyle.simple
    @Environment(\.textScale) private var textScale

    var body: some View {
        switch entry.kind {
        case .compaction:
            CompactionDivider(entry: entry, agent: agent)
        case .tool:
            ToolCallView(entry: entry, isRunning: isRunning)
        case .question:
            AttentionLabel(reason: entry.body, symbol: StatusKind.needsYou.symbol, kind: .needsYou)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14).padding(.vertical, 12)
                .background(palette.color(.needsYou).opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.color(.needsYou).opacity(0.35)))
        case .userMessage:
            // Your side of the conversation is the right one, in a bubble as wide as what you typed.
            TrailingBubbleLayout(maxWidth: 620 * textScale, leadingInset: 80) {
                VStack(alignment: .leading, spacing: 10) {
                    if !entry.body.isEmpty || entry.attachments.isEmpty {
                        ClampedText(text: entry.body, limit: ToolCallLimits.message, size: style == .code ? 12.5 : 13,
                                    isMonospaced: style == .code, fillsWidth: false, name: "message")
                    }
                    if !entry.attachments.isEmpty { SentAttachmentsView(attachments: entry.attachments) }
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(AgenticiousStyle.violet.opacity(0.2), in: RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(AgenticiousStyle.violet.opacity(0.55)))
                .accessibilityElement(children: .contain).accessibilityLabel(entry.displayTitle)
            }
            .padding(.vertical, 4)
        case .message:
            let reply = MarkdownBlocks.reply(entry.body, agent: agent, directory: directory)
            VStack(alignment: .leading, spacing: 8) {
                ActivityMarkdown(blocks: reply.blocks)
                if endsTurn { CopyButton(text: reply.copyText, label: "Copy reply").frame(maxWidth: .infinity, alignment: .trailing) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain).accessibilityLabel(entry.displayTitle)
        case .error:
            VStack(alignment: .leading, spacing: 8) {
                Label(entry.displayTitle, systemImage: "exclamationmark.triangle.fill")
                    .scaledFont(.callout.weight(.semibold)).foregroundStyle(AgenticiousStyle.coral)
                ActivityMarkdown(blocks: MarkdownBlocks.parse(entry.body))
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(AgenticiousStyle.coral.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(AgenticiousStyle.coral.opacity(0.5)))
        }
    }
}

extension ActivityView {
    /// The agent's last message of each turn: the one before yours, and the latest once it stops working.
    static func turnEnds(_ entries: [ActivityEntry], isWorking: Bool) -> Set<String> {
        var ends: Set<String> = []
        var last: String?
        for entry in entries {
            if entry.kind == .message { last = entry.id }
            if entry.kind == .userMessage, let id = last {
                ends.insert(id)
                last = nil
            }
        }
        if !isWorking, let last { ends.insert(last) }
        return ends
    }

    /// Checking an unchanged log is one look at its size and date, so it happens often. A long log takes a while to
    /// read again, and finding one walks a folder: both wait longer.
    static func pause(hasLog: Bool, lastRead: Duration) -> Duration {
        hasLog ? min(max(.milliseconds(400), lastRead * 4), .seconds(2)) : .seconds(2)
    }
}

/// Pins a bubble to the trailing edge, only as wide as its content and at most `maxWidth`.
struct TrailingBubbleLayout: Layout {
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
                    ActivityMarkdown(blocks: MarkdownBlocks.parse(entry.body))
                }
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(AgenticiousStyle.violet.opacity(0.2)))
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
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(agent.displayName) is working")
    }
}

private struct ActivityMarkdown: View {
    let blocks: [MarkdownBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case let .paragraph(text):
                    LinkedMarkdownText(text: text)
                case let .gallery(images):
                    ReplyGallery(images: images).id(images.map(\.url))
                case let .citation(citation):
                    FileCitationView(citation: citation)
                case let .status(name, title):
                    Label {
                        Text(verbatim: title).textSelection(.enabled)
                    } icon: {
                        Image(systemName: name == "browser-complete" ? "globe" : "info.circle")
                    }
                    .scaledFont(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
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
                        .background(AgenticiousStyle.sunken, in: RoundedRectangle(cornerRadius: 6))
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

private struct FileCitationView: View {
    let citation: CodexFileCitation

    var body: some View {
        Group {
            switch citation {
            case .file(let path):
                Button { SafeLink.reveal(path) } label: {
                    Label(URL(filePath: path, directoryHint: .notDirectory).lastPathComponent, systemImage: "doc")
                        .truncationMode(.middle)
                        .attachmentPill()
                }
                .help("Show in Finder: \(path)")
            case .web(let url):
                Link(destination: url) {
                    Label(url.absoluteString, systemImage: "arrow.up.right.square").attachmentPill()
                }
                .help(url.absoluteString)
            }
        }
        .buttonStyle(.plain).linkCursor()
        .foregroundStyle(AgenticiousStyle.violet)
        .lineLimit(1)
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
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.08)))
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
