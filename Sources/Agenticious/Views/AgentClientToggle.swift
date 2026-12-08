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
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
    }

    @ViewBuilder
    private var status: some View {
        switch clients.installed?.contains(agent) {
        case true?:
            Label("Installed on this Mac. If it asks you to sign in, run \(agent.loginCommand) in Terminal.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(AgenticiousStyle.violet)
        case false?:
            Label("Not installed yet. To install it, run npm install -g \(agent.npmPackage) in Terminal (needs Node.js).", systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        case nil:
            Text(clients.isDetecting ? "Checking whether it's installed…" : "Not checked yet")
                .foregroundStyle(.secondary)
        }
    }
}
