import SwiftUI

/// One coding agent to turn on or off, with whether the login shell finds its CLI and how to get it.
struct AgentClientToggle: View {
    @EnvironmentObject private var clients: AgentClients
    let agent: AgentKind
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(alignment: .top, spacing: 12) {
                ProviderIcon(agent: agent, size: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(agent.displayName).scaledFont(.headline)
                    status.scaledFont(.caption).textSelection(.enabled)
                }
            }
        }
        .toggleStyle(.switch)
    }

    @ViewBuilder
    private var status: some View {
        switch clients.installed?.contains(agent) {
        case true?:
            Label("Installed · sign in once with \(agent.loginCommand)", systemImage: "checkmark.circle.fill")
                .foregroundStyle(AgenticiousStyle.violet)
        case false?:
            Label("Not found · install with npm install -g \(agent.npmPackage)", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        case nil:
            Text(clients.isDetecting ? "Looking for the \(agent.command) command…" : "Not checked yet")
                .foregroundStyle(.secondary)
        }
    }
}
