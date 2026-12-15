import SwiftUI

/// In the sidebar, above History, while an update downloads or waits for a restart.
struct UpdateReadyCard: View {
    @EnvironmentObject private var updater: AppUpdater
    @EnvironmentObject private var updates: UpdateCenter

    var body: some View {
        switch updater.state {
        case .idle:
            EmptyView()
        case let .downloading(version):
            card(title: "Downloading Agenticious \(version)", restarts: false) {
                Text("Installs and reopens once no agent is working.")
            }
        case let .ready(version):
            card(title: "Agenticious \(version) is ready") {
                Text(updater.installsWhenAgentsFinish ? "Installs and reopens once no agent is working, or when you quit."
                     : "Installs when you quit.")
            } secondary: {
                if !updater.installsWhenAgentsFinish {
                    WhenAgentsFinishButton(isPrimary: false)
                }
            }
        case let .restartingSoon(version, at):
            card(title: "Agenticious \(version) is ready") {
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

    private func card(title: String, restarts: Bool = true, @ViewBuilder detail: () -> some View,
                      @ViewBuilder secondary: () -> some View = { EmptyView() }) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: "arrow.down.circle.fill")
                .scaledFont(.callout.weight(.semibold))
                .foregroundStyle(AgenticiousStyle.lime)
            detail().scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if restarts {
                HStack(spacing: 8) {
                    RestartNowButton()
                    secondary()
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AgenticiousStyle.lime.opacity(0.35)))
    }
}

/// Downloads the update if needed, then installs it and opens Agenticious again once no agent is working.
struct WhenAgentsFinishButton: View {
    @EnvironmentObject private var updater: AppUpdater
    @EnvironmentObject private var updates: UpdateCenter
    var isPrimary = true

    var body: some View {
        Button(updater.state == .idle ? "Install when agents finish" : "When agents finish", systemImage: "hourglass",
               action: updater.installWhenAgentsFinish)
            .buttonStyle(AgenticiousButtonStyle(isPrimary: isPrimary, isCompact: true))
            .disabled(updates.installing != nil || (updater.state == .idle && !updater.canCheck))
            .help("Download the update now, then restart to install it once no agent is working. Agenticious opens again by itself, and running agents aren't interrupted.")
    }
}

struct RestartNowButton: View {
    @EnvironmentObject private var updater: AppUpdater
    @EnvironmentObject private var updates: UpdateCenter

    var body: some View {
        Button("Restart now", systemImage: "arrow.clockwise", action: updater.restartNow)
            .buttonStyle(AgenticiousButtonStyle(isCompact: true))
            .disabled(updates.installing != nil)
            .help("Quit, install the update and open Agenticious again. Running agents stop; Resume continues them.")
    }
}

struct ToolUpdateCards: View {
    @EnvironmentObject private var updates: UpdateCenter

    var body: some View {
        if !updates.pending.isEmpty {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 8) { cards }
                ScrollView { VStack(spacing: 8) { cards } }
            }
            .frame(maxHeight: 200)
        }
    }

    private var cards: some View {
        ForEach(updates.pending) { update in
            VStack(alignment: .leading, spacing: 10) {
                Label("\(update.name) \(update.latest) is available", systemImage: "arrow.down.circle.fill")
                    .scaledFont(.callout.weight(.semibold))
                    .foregroundStyle(AgenticiousStyle.lime)
                Text(updates.error(for: update) ?? "You have \(update.installed). Agents you start after updating use the new version.")
                    .scaledFont(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    ToolUpdateButton(update: update)
                    Button("Later") { updates.postpone(update) }
                        .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                        .disabled(updates.installing == update)
                        .help("Hide this until a newer version comes out. Settings → Updates still lists it.")
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AgenticiousStyle.lime.opacity(0.35)))
        }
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
                            HStack(spacing: 8) {
                                switch updater.state {
                                case .idle:
                                    Button("Install now…") { updater.checkForUpdates() }
                                        .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                                        .disabled(updates.installing != nil || !updater.canCheck)
                                        .help("Open the update window to download and install now. Running agents stop; Resume continues them.")
                                    WhenAgentsFinishButton()
                                case .downloading:
                                    Button("Downloading…") {}
                                        .buttonStyle(AgenticiousButtonStyle(isCompact: true))
                                        .disabled(true)
                                case .ready, .restartingSoon:
                                    if !updater.installsWhenAgentsFinish { WhenAgentsFinishButton(isPrimary: false) }
                                    RestartNowButton()
                                }
                            }
                        }
                    }
                    ForEach(clients.enabled) { agent in
                        Divider()
                        let release = updates.releases[agent]
                        row(agent.displayName, version: release?.installation.version,
                            latest: release?.available == true ? release?.latest : nil,
                            status: updates.providerStatus(agent), icon: { ProviderIcon(agent: agent, size: 24) }) {
                            if let release, release.available {
                                ToolUpdateButton(update: .provider(release))
                            }
                        }
                    }
                    if updates.ohMyZsh != nil || updates.shellError != nil {
                        Divider()
                        let update = updates.ohMyZsh.map(ToolUpdate.ohMyZsh)
                        row("Oh My Zsh", version: update?.installed,
                            latest: updates.ohMyZsh?.available == true ? update?.latest : nil,
                            status: updates.shellStatus, icon: { Image(systemName: "terminal").font(.title2) }) {
                            if let update, updates.ohMyZsh?.available == true {
                                ToolUpdateButton(update: update)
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
                        if $0 { Task { await updates.checkIfDue(announcing: false) } }
                    })
                    Text("Checks for updates \(BackgroundCheck.label(for: updates.interval).lowercased()), even in the background. Agenticious updates your coding agents and Oh My Zsh only when you choose Update. New sessions use the new version.")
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

struct ToolUpdateButton: View {
    @EnvironmentObject private var updates: UpdateCenter
    let update: ToolUpdate

    var body: some View {
        Button(updates.installing == update ? "Updating…" : "Update", systemImage: "arrow.down.circle") {
            let folder = updates.directory
            Task { await updates.install(update, in: folder) }
        }
        .buttonStyle(AgenticiousButtonStyle(isCompact: true))
        .disabled(updates.checking || updates.installing != nil)
        .accessibilityLabel("Update \(update.name) to \(update.latest)")
    }
}
