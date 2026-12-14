import SwiftUI

/// In the sidebar, above History, while a downloaded update waits for a restart.
struct UpdateReadyCard: View {
    @EnvironmentObject private var updater: AppUpdater

    var body: some View {
        switch updater.state {
        case .idle:
            EmptyView()
        case let .ready(version):
            card(version: version) {
                Text(updater.installWhenIdle ? "Installs when no agent is working, or when you quit." : "Installs when you quit.")
            }
        case let .restartingSoon(version, at):
            card(version: version) {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    Text("Restarting to update in \(max(0, Int(at.timeIntervalSince(context.date).rounded(.up))))s.")
                        .monospacedDigit()
                }
            } secondary: {
                Button("Not now", action: updater.notNow)
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                    .help("Install at the next quit or Restart now instead.")
            }
        }
    }

    private func card(version: String, @ViewBuilder detail: () -> some View,
                      @ViewBuilder secondary: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Agenticious \(version) is ready", systemImage: "arrow.down.circle.fill")
                .scaledFont(.callout.weight(.semibold))
                .foregroundStyle(AgenticiousStyle.lime)
            detail().scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button("Restart now", systemImage: "arrow.clockwise", action: updater.restartNow)
                    .buttonStyle(AgenticiousButtonStyle(isCompact: true))
                    .help("Quit, install the update and open Agenticious again. Running agents stop; Resume continues them.")
                secondary()
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AgenticiousStyle.lime.opacity(0.35)))
    }
}

/// Settings → Updates: the version you have, checking for a newer one, and when updates download and install.
struct UpdatesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text("Updates").scaledFont(.system(size: 30, weight: .bold, design: .rounded))
                UpdateOptions()
            }
            .padding(28).frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct UpdateOptions: View {
    @EnvironmentObject private var updater: AppUpdater

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline) {
                Text("Agenticious \(updater.version)")
                Spacer()
                Button("Check for Updates…", action: updater.checkForUpdates)
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                    .disabled(!updater.isAvailable || !updater.canCheck)
            }
            if updater.isAvailable {
                Divider()
                Toggle("Check for updates automatically", isOn: Binding { updater.automaticallyChecks } set: { updater.automaticallyChecks = $0 })
                Toggle("Download updates in the background", isOn: Binding { updater.automaticallyDownloads } set: { updater.automaticallyDownloads = $0 })
                    .disabled(!updater.automaticallyChecks)
                Text("A downloaded update installs the next time Agenticious quits. Without background downloads, Agenticious asks before downloading.")
                    .scaledFont(.caption).foregroundStyle(.secondary)
                Divider()
                Toggle("Restart to update once no agent is working", isOn: $updater.installWhenIdle)
                Text("Waits until no agent is starting, working or running background work, and you haven't used the app for two minutes, then restarts after a one-minute notice in the sidebar. Agents waiting for you are stopped and can be resumed.")
                    .scaledFont(.caption).foregroundStyle(.secondary)
            } else {
                Text("This is a development build. The app downloaded from GitHub Releases updates itself.")
                    .scaledFont(.caption).foregroundStyle(.secondary)
            }
        }
        .toggleStyle(.switch).padding(20)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
    }
}
