import SwiftUI

struct RenameSessionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    let session: AgentSession

    init(session: AgentSession) {
        self.session = session
        _title = State(initialValue: session.titleText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Rename run", systemImage: "pencil")
                .scaledFont(.title2.bold())
            HStack(spacing: 4) {
                Text(verbatim: session.titlePrefix)
                    .scaledFont(.headline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                TextField("Run title", text: $title)
                    .scaledFont(.body)
                    .frame(minWidth: 220)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    session.rename(title)
                    dismiss()
                }
                .buttonStyle(AgenticiousButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(session.normalizedTitle(title).isEmpty)
            }
        }
        .padding(24)
        .frame(width: 500)
        .background(AgenticiousStyle.panel)
    }
}
