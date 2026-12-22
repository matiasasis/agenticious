import AppKit
import SwiftUI

/// What the agent did, in the conversation. Commands and file changes get a card with the start of their text;
/// everything else (reading, searching, connected tools) is one quiet line. Both open up on request.
struct ToolCallView: View {
    let entry: ActivityEntry
    let isRunning: Bool

    var body: some View {
        if entry.isCommand || entry.isDiff {
            ToolCard(entry: entry, isRunning: isRunning)
        } else {
            ToolLine(entry: entry, isRunning: isRunning)
        }
    }
}

enum ToolCallLimits {
    static let command = 3
    static let diff = 10
    static let output = 6
    /// A failure is worth more room: what went wrong is often a few lines down.
    static let failedOutput = 14
    static let message = 12

    static func output(_ state: ActivityEntry.State) -> Int { state == .failed ? failedOutput : output }
}

private struct ToolCard: View {
    let entry: ActivityEntry
    let isRunning: Bool

    /// An edit's result only says that it worked; it matters when it didn't.
    private var showsOutput: Bool { !entry.output.isEmpty && (!entry.isDiff || entry.state == .failed) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    caption.scaledFont(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    ToolStateIcon(state: entry.state, isRunning: isRunning)
                    CopyButton(text: entry.body, label: entry.isDiff ? "Copy change" : "Copy command")
                }
                ClampedText(text: entry.body, limit: entry.isDiff ? ToolCallLimits.diff : ToolCallLimits.command,
                            size: 12, isDiff: entry.isDiff, name: entry.isDiff ? "change" : "command")
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AgenticiousStyle.panel)
            if showsOutput {
                ClampedText(text: entry.output, limit: ToolCallLimits.output(entry.state), size: 11.5, name: "output")
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.black.opacity(0.22))
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6)
            .stroke(entry.state == .failed ? AgenticiousStyle.coral.opacity(0.5) : Color.primary.opacity(0.08)))
    }

    @ViewBuilder private var caption: some View {
        if entry.isDiff, let file = entry.file, file.hasPrefix("/") {
            Button { SafeLink.reveal(file) } label: { Text(entry.detail ?? file) }
                .buttonStyle(.plain).linkCursor().help("Show in Finder")
        } else {
            Text((entry.isDiff ? entry.detail : entry.directory) ?? entry.displayTitle)
                .help(entry.isDiff ? entry.displayTitle : "The folder this ran in")
        }
    }
}

private struct ToolLine: View {
    let entry: ActivityEntry
    let isRunning: Bool
    @State private var expanded = false

    private var symbol: String {
        switch entry.title {
        case "Read", "read_file", "view_image": "doc.text"
        case "Glob", "Grep": "magnifyingglass"
        case "WebFetch", "WebSearch": "globe"
        case "AskUserQuestion": "questionmark.bubble"
        default: "wrench.and.screwdriver"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { expanded.toggle() } label: {
                HStack(spacing: 8) {
                    Image(systemName: symbol).scaledFrame(width: 16)
                    Text(entry.displayTitle).fixedSize()
                    if let detail = entry.detail {
                        Text(detail).scaledFont(.system(size: 11.5, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                    }
                    ToolStateIcon(state: entry.state, isRunning: isRunning)
                    Image(systemName: expanded ? "chevron.down" : "chevron.right").scaledFont(.caption2).opacity(0.6)
                    Spacer(minLength: 0)
                }
                .scaledFont(.system(size: 12)).foregroundStyle(.secondary).contentShape(Rectangle())
            }
            .buttonStyle(.plain).linkCursor()
            .help(expanded ? "Hide details" : "Show details")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")
            if expanded || (entry.state == .failed && !entry.output.isEmpty) { details }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 10) {
            if expanded {
                if let file = entry.file, file.hasPrefix("/") {
                    Button { SafeLink.reveal(file) } label: { Text(file) }
                        .buttonStyle(.plain).linkCursor().help("Show in Finder")
                        .scaledFont(.system(size: 11, design: .monospaced)).foregroundStyle(AgenticiousStyle.violet)
                }
                ClampedText(text: entry.body, limit: ToolCallLimits.diff, size: 11.5, name: "input")
            }
            if !entry.output.isEmpty {
                if expanded { Divider() }
                ClampedText(text: entry.output, limit: ToolCallLimits.output(entry.state), size: 11.5, name: "output")
            }
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6)
            .stroke(entry.state == .failed ? AgenticiousStyle.coral.opacity(0.5) : Color.primary.opacity(0.08)))
    }
}

/// Quiet when a call worked, which is nearly always.
private struct ToolStateIcon: View {
    let state: ActivityEntry.State
    let isRunning: Bool

    var body: some View {
        switch state {
        case .running where isRunning:
            ProgressView().controlSize(.mini).help("Running").accessibilityLabel("Running")
        case .running:
            Image(systemName: "minus.circle").scaledFont(.caption).foregroundStyle(.secondary)
                .help("No result recorded").accessibilityLabel("No result recorded")
        case .failed:
            Label("Failed", systemImage: "xmark").scaledFont(.caption.weight(.semibold)).foregroundStyle(AgenticiousStyle.coral)
        case .completed, .unknown:
            EmptyView()
        }
    }
}

struct CopyButton: View {
    let text: String
    let label: String
    @State private var copied = false

    var body: some View {
        Button(label, systemImage: copied ? "checkmark" : "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        }
        .labelStyle(.iconOnly).buttonStyle(.plain).scaledFont(.caption).foregroundStyle(.secondary).help(label)
    }
}

/// The first lines of a long text in monospace, and a button for the rest. It counts lines as they wrap on screen,
/// so one endless line is cut like many short ones.
struct ClampedText: View {
    let text: String
    let limit: Int
    var size: CGFloat = 12
    var isDiff = false
    /// What the button names: "Show full command".
    let name: String
    @State private var expanded = false
    @State private var shownHeight: CGFloat = 0
    @State private var fullHeight: CGFloat = 0

    /// Enough to fill the limit at any width, so a huge output isn't laid out to show six lines of it.
    static func preview(_ text: String, limit: Int) -> String {
        let lines = text.split(separator: "\n", maxSplits: limit + 1, omittingEmptySubsequences: false).prefix(limit + 1)
        return String(lines.joined(separator: "\n").prefix((limit + 1) * 400))
    }

    var body: some View {
        let preview = Self.preview(text, limit: limit)
        let isCut = preview.count < text.count || fullHeight > shownHeight + 1
        VStack(alignment: .leading, spacing: 6) {
            if expanded {
                styled(text).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            } else {
                styled(preview).lineLimit(limit).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
                    .background(alignment: .topLeading) {
                        styled(preview).lineLimit(limit + 1).fixedSize(horizontal: false, vertical: true)
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                            .hidden().accessibilityHidden(true)
                    }
            }
            if isCut || expanded {
                Button { expanded.toggle() } label: {
                    Label(expanded ? "Show less" : "Show full \(name)" + lineCount, systemImage: expanded ? "chevron.up" : "chevron.down")
                }
                .buttonStyle(.plain).linkCursor()
                .scaledFont(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var lineCount: String {
        let count = text.split(separator: "\n", omittingEmptySubsequences: false).count
        return count > limit ? " · \(count) lines" : ""
    }

    private func styled(_ text: String) -> Text {
        let font = ScaledFont.system(size: size, design: .monospaced)
        guard isDiff else { return Text(verbatim: text).scaledFont(font, scale) }
        var colored = AttributedString()
        for (index, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
            var part = AttributedString((index > 0 ? "\n" : "") + line)
            if line.hasPrefix("+") { part.foregroundColor = AgenticiousStyle.lime }
            else if line.hasPrefix("-") { part.foregroundColor = AgenticiousStyle.coral }
            else { part.foregroundColor = .secondary }
            colored.append(part)
        }
        return Text(colored).scaledFont(font, scale)
    }

    @Environment(\.textScale) private var scale
}
