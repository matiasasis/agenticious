import Foundation

/// Something the app has to tell you, shown in its own window rather than a system alert: a short title, then one
/// paragraph for each thing to know.
struct AppMessage: Hashable, Identifiable {
    var title: String
    var details: [String]
    var findings: [WorkFinding]

    /// The same message twice is one message, so a binding that rebuilds it doesn't reopen the window.
    var id: Self { self }

    init(_ title: String, details: [String] = [], findings: [WorkFinding] = []) {
        self.title = title
        self.findings = findings
        self.details = details.filter { !$0.isEmpty }
    }

    init(_ title: String, _ detail: String) {
        self.init(title, details: [detail])
    }

    /// Everything it says, for VoiceOver and for tests.
    var text: String { ([title] + details).joined(separator: "\n\n") }
}

/// A question asked before something that can't be undone. Cancel is always the other answer.
struct AppConfirmation: Identifiable {
    let id = UUID()
    var title: String
    var detail = ""
    /// The button that goes ahead, named for what it does: "Delete Fix a bug", not "OK".
    var confirm: String
    var action: () -> Void
}
