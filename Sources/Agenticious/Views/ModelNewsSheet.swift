import SwiftUI

/// "A new model is available": shown in the main window when the model check finds one, with a way to try it.
struct ModelNewsSheet: View {
    @EnvironmentObject private var store: SessionStore
    @EnvironmentObject private var news: ModelNews
    @AppStorage("lastAgent") private var lastAgent: AgentKind = .claude
    @AppStorage("claudeModel") private var claudeModel = ""
    @AppStorage("codexModel") private var codexModel = ""
    /// Kept while the sheet closes, so its rows don't vanish mid-animation.
    @State private var items: [ModelNewsItem] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                Image(systemName: "sparkles")
                    .scaledFont(.system(size: 26))
                    .foregroundStyle(AgenticiousStyle.lime)
                    .scaledFrame(width: 44, height: 44)
                    .background(AgenticiousStyle.lime.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
                VStack(alignment: .leading, spacing: 4) {
                    Text(items.count == 1 ? "A new model is available" : "New models are available")
                        .scaledFont(.system(size: 22, weight: .bold, design: .rounded))
                    Text("Pick it under Model when you summon an agent. It's marked NEW there.")
                        .scaledFont(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(24)

            VStack(spacing: 10) {
                ForEach(items) { item in row(item) }
            }
            .padding(.horizontal, 24)

            HStack {
                Text("Agenticious checks for new models every hour while it's open. Change that in Preferences → Background refresh.")
                    .scaledFont(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 16)
                Button("Got it", action: dismiss)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(AgenticiousButtonStyle())
            }
            .padding(24)
        }
        .frame(width: 560)
        .background(AgenticiousStyle.ink)
        .preferredColorScheme(.dark)
        .onAppear { if items.isEmpty { items = news.pending } }
    }

    private func row(_ item: ModelNewsItem) -> some View {
        HStack(spacing: 14) {
            ProviderIcon(agent: item.agent, size: 26).foregroundStyle(Color.primary)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(item.release.name).scaledFont(.title3.weight(.semibold)).foregroundStyle(AgenticiousStyle.lime)
                    Text("NEW")
                        .scaledFont(.system(size: 9, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .foregroundStyle(AgenticiousStyle.ink)
                        .background(AgenticiousStyle.lime, in: Capsule())
                }
                Text("In \(item.agent.displayName). Choosing \(item.release.family) under Model runs it.")
                    .scaledFont(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 12)
            Button("Use it", systemImage: "sparkles") { use(item) }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                .help("Summon an agent with \(item.release.name)")
        }
        .padding(14)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AgenticiousStyle.lime.opacity(0.3)))
    }

    /// Picks the model's family for that agent, so this and later agents run the newest, and opens the Summon window.
    private func use(_ item: ModelNewsItem) {
        lastAgent = item.agent
        if item.agent == .claude { claudeModel = item.release.pickerID } else { codexModel = item.release.pickerID }
        dismiss()
        // After this sheet has gone: the window shows one sheet at a time.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            store.composer = Composer(project: store.composerProject)
        }
    }

    private func dismiss() {
        news.pending = []
    }
}
