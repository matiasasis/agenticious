import SwiftUI

/// Shown wherever a workspace can be added and in Settings, so the person agrees to the trust where it starts.
struct WorkspaceTrustToggle: View {
    @AppStorage(FolderTrust.defaultsKey) private var trustsWorkspaces = true

    var body: some View {
        Toggle("Trust the workspaces you add (recommended)", isOn: $trustsWorkspaces)
        Text("Agents start straight away instead of stopping to ask whether you trust the folder. Agenticious answers Yes for you in Claude Code's and Codex's own settings. Turn this off to answer that question yourself the first time an agent works in a folder.")
            .scaledFont(.caption).foregroundStyle(.secondary)
    }
}
