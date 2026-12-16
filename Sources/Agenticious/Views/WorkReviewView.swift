import SwiftUI

struct WorkReviewView: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage("lastAgent") private var lastAgent: AgentKind = .claude
    @State private var choice: AgentKind?
    @State private var failure: String?
    var retained: [WorkFinding]?

    private var agent: AgentKind { store.clients.preferred(choice ?? lastAgent) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Label("Work to review", systemImage: "doc.text.magnifyingglass")
                    .scaledFont(.title2.bold())
                Spacer()
                if retained == nil {
                    if store.checkingWork { ProgressView().controlSize(.small) }
                    Button("Refresh", systemImage: "arrow.clockwise", action: store.checkWork)
                        .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                        .disabled(store.checkingWork)
                }
            }
            let results = VStack(alignment: .leading, spacing: 12) {
                if retained == nil { reportSummary }
                ForEach(retained ?? store.workReport?.findings ?? []) { finding in
                    card(finding)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(4)
            ViewThatFits(in: .vertical) {
                results.fixedSize(horizontal: false, vertical: true)
                ScrollView { results }
            }
            Spacer(minLength: 0)
            Divider()
            Text("An agent will inspect the folder you choose and suggest what to keep. \(agent == .claude ? "Claude Code starts in plan mode." : "Codex starts in read-only mode.") Review any requests for additional access.")
                .scaledFont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let failure { Text(failure).foregroundStyle(AgenticiousStyle.coral) }
            HStack {
                Picker("Investigate with", selection: Binding(get: { agent }, set: { choice = $0 })) {
                    ForEach(store.clients.enabled) { agent in Text(agent.displayName).tag(agent) }
                }
                .fixedSize()
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(24)
        .frame(width: 620, height: retained?.count == 1 ? 380 : 580)
        .background(AgenticiousStyle.ink)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder private var reportSummary: some View {
        if store.checkingWork {
            Text("Checking project worktrees…")
        } else if let report = store.workReport {
            Text("Checked \(report.checked) idle worktrees · \(report.checkedAt.formatted())")
                .scaledFont(.callout).foregroundStyle(.secondary)
            if report.findings.isEmpty {
                Text(report.checked == 0 ? "No idle Git worktrees to check." : "No outstanding changes found.")
            } else {
                Text("Local commits don’t appear on any remote branch last seen on this Mac. Those records may be out of date.")
                    .scaledFont(.callout).foregroundStyle(.secondary)
            }
            if !report.skipped.isEmpty {
                DisclosureGroup("Couldn’t check \(report.skipped.count) folders") {
                    Text(report.skipped.joined(separator: "\n")).textSelection(.enabled)
                }
            }
        }
    }

    private func card(_ finding: WorkFinding) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(finding.branch, systemImage: "arrow.triangle.branch").scaledFont(.headline)
            Text(finding.path).scaledFont(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            Text(finding.summary).scaledFont(.callout.weight(.semibold)).foregroundStyle(.orange)
            HStack {
                Button("Show in Finder") {
                    NSWorkspace.shared.selectFile(finding.path, inFileViewerRootedAtPath: "")
                }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                Spacer()
                Button("Start investigation", systemImage: "magnifyingglass") {
                    do {
                        try store.investigate(finding, with: agent)
                        dismiss()
                    } catch {
                        failure = error.localizedDescription
                    }
                }
                .buttonStyle(AgenticiousButtonStyle(isCompact: true))
                .disabled(retained == nil && store.checkingWork)
            }
        }
        .accessibilityElement(children: .contain)
        .padding(16)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 14))
    }
}
