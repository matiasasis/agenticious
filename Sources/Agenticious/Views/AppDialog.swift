import SwiftUI

extension View {
    /// Shows a message in the app's own window until it is dismissed. Its own view, so it doesn't share a
    /// presentation slot with the sheets beside it.
    func appMessage(_ message: Binding<AppMessage?>) -> some View {
        background { Color.clear.sheet(item: message) { AppMessageDialog(message: $0) } }
    }

    /// Asks before something that can't be undone, in the app's own window.
    func appConfirmation(_ confirmation: Binding<AppConfirmation?>) -> some View {
        background { Color.clear.sheet(item: confirmation) { AppConfirmationDialog(confirmation: $0) } }
    }
}

struct AppMessageDialog: View {
    @Environment(\.dismiss) private var dismiss
    let message: AppMessage
    @State private var reviewing = false

    var body: some View {
        if reviewing {
            WorkReviewView(retained: message.findings)
        } else {
            warning
        }
    }

    private var warning: some View {
        AppDialog(symbol: "exclamationmark.triangle.fill", tint: .orange, title: message.title, details: message.details) {
            if !message.findings.isEmpty {
                Button("Investigate…", systemImage: "magnifyingglass") { reviewing = true }
                    .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
            }
            Button("OK") { dismiss() }
                .buttonStyle(AgenticiousButtonStyle())
                .keyboardShortcut(.defaultAction)
                // Escape closes it too. A button no one sees, because a key press only reaches a view that has focus.
                .background {
                    Button("Close") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .opacity(0)
                        .accessibilityHidden(true)
                }
        }
    }
}

struct AppConfirmationDialog: View {
    @Environment(\.dismiss) private var dismiss
    let confirmation: AppConfirmation

    var body: some View {
        AppDialog(symbol: "questionmark.circle.fill", tint: AgenticiousStyle.violet, title: confirmation.title,
                  details: confirmation.detail.isEmpty ? [] : [confirmation.detail]) {
            Button("Cancel") { dismiss() }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false))
                .keyboardShortcut(.cancelAction)
            // Not the default button: Return shouldn't delete anything.
            Button(confirmation.confirm) {
                dismiss()
                confirmation.action()
            }
            .buttonStyle(AgenticiousButtonStyle(tint: AgenticiousStyle.coral))
        }
    }
}

/// The card both dialogs share: a symbol, a title, what there is to know, and the buttons.
private struct AppDialog<Buttons: View>: View {
    let symbol: String
    let tint: Color
    let title: String
    let details: [String]
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .top, spacing: 16) {
                Image(systemName: symbol)
                    .scaledFont(.system(size: 22))
                    .foregroundStyle(tint)
                    .scaledFrame(width: 44, height: 44)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 10) {
                    Text(title)
                        .scaledFont(.system(size: 18, weight: .bold, design: .rounded))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if !details.isEmpty {
                        // A long error scrolls here, so the buttons stay in the window.
                        ScrollView {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(Array(details.enumerated()), id: \.offset) { _, detail in
                                    Text(detail)
                                        .scaledFont(.callout)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            // Selectable, so an error can be copied.
                            .textSelection(.enabled)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                        .scaledFrame(maxHeight: 300)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                buttons
            }
        }
        .padding(24)
        .scaledFrame(width: 460)
        .background(AgenticiousStyle.ink)
        .preferredColorScheme(.dark)
    }
}
