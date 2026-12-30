import SwiftUI

struct RenameSessionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    let session: AgentSession

    init(session: AgentSession) {
        self.session = session
        _title = State(initialValue: session.displayTitle)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("Rename run", systemImage: "pencil")
                .scaledFont(.title2.bold())
            VStack(alignment: .leading, spacing: 6) {
                TaskPresetLabel(type: session.displayedTaskType)
                TextField("Run title", text: $title)
                    .scaledFont(.body)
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
