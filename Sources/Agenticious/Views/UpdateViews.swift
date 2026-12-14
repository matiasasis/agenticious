import SwiftUI

/// In the sidebar, above History, while a downloaded update waits for a restart.
struct UpdateReadyCard: View {
    @EnvironmentObject private var updater: AppUpdater
    @EnvironmentObject private var updates: UpdateCenter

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
                    .disabled(updates.installing != nil)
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

struct UpdatesView: View {
    @EnvironmentObject private var updates: UpdateCenter
    @EnvironmentObject private var updater: AppUpdater
    @EnvironmentObject private var clients: AgentClients

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Updates").scaledFont(.system(size: 30, weight: .bold, design: .rounded))
                    Spacer()
                    Button(updates.checking ? "Checking…" : "Check for updates", systemImage: "arrow.clockwise") { updates.checkAll() }
                        .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                        .disabled(updates.checking || updates.installing != nil)
                }
                VStack(alignment: .leading, spacing: 14) {
                    row("Agenticious", version: updater.isAvailable ? updater.version : nil, latest: updater.availableVersion,
                        status: updater.isAvailable ? updater.checkStatus : "Development build", icon: {
                        if let url = Bundle.module.url(forResource: "BundleIcon", withExtension: "png"), let icon = NSImage(contentsOf: url) {
                            Image(nsImage: icon).resizable().scaledToFit().frame(width: 28, height: 28)
                        }
                    }) {
                        if updater.availableVersion != nil {
                            Button(updater.state == .idle ? "Update…" : "Restart now") {
                                if updater.state == .idle { updater.checkForUpdates() } else { updater.restartNow() }
                            }
                            .buttonStyle(AgenticiousButtonStyle(isCompact: true))
                            .disabled(updates.installing != nil || (updater.state == .idle && !updater.canCheck))
                        }
                    }
                    ForEach(clients.enabled) { agent in
                        Divider()
                        let release = updates.releases[agent]
                        row(agent.displayName, version: release?.installation.version,
                            latest: release?.available == true ? release?.latest : nil,
                            status: updates.providerStatus(agent), icon: { ProviderIcon(agent: agent, size: 24) }) {
                            if let release, release.available {
                                ProviderUpdateButton(release: release)
                            }
                        }
                    }
                }
                .padding(18)
                .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
                Text("Provider installations in " + (updates.directory as NSString).abbreviatingWithTildeInPath)
                    .scaledFont(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                VStack(alignment: .leading, spacing: 14) {
                    Toggle("Check for updates automatically", isOn: Binding { updater.automaticallyChecks } set: {
                        updater.automaticallyChecks = $0
                        if $0 { Task { await updates.checkIfDue() } }
                    })
                    Text("Agenticious asks before installing a provider update. New agents use the updated version.")
                        .scaledFont(.caption).foregroundStyle(.secondary)
                    if updater.isAvailable {
                        Divider()
                        Toggle("Download Agenticious updates in the background", isOn: Binding { updater.automaticallyDownloads } set: { updater.automaticallyDownloads = $0 })
                            .disabled(!updater.automaticallyChecks)
                        Toggle("Restart to update once no agent is working", isOn: $updater.installWhenIdle)
                        Text("After two idle minutes, Agenticious gives you a minute to postpone the restart. You can also install a downloaded update by quitting.")
                            .scaledFont(.caption).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch).padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
            }
            .padding(28).frame(maxWidth: 760, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func row(_ name: String, version: String?, latest: String?, status: String,
                     @ViewBuilder icon: () -> some View, @ViewBuilder action: () -> some View) -> some View {
        HStack(spacing: 12) {
            icon().frame(width: 30)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).scaledFont(.headline)
                Text([version, latest.map { "→ " + $0 }, status].compactMap { $0 }.joined(separator: "  "))
                    .scaledFont(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            action()
        }.frame(minHeight: 40)
    }
}

struct ProviderUpdateButton: View {
    @EnvironmentObject private var updates: UpdateCenter
    let release: ProviderRelease

    var body: some View {
        Button(updates.installing == release.installation.agent ? "Updating…" : "Update", systemImage: "arrow.down.circle") {
            let folder = updates.directory
            Task { await updates.install(release, in: folder) }
        }
        .buttonStyle(AgenticiousButtonStyle(isCompact: true))
        .disabled(updates.checking || updates.installing != nil)
        .accessibilityLabel("Update \(release.installation.agent.displayName) to \(release.latest)")
    }
}
