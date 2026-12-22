import SwiftUI

/// Claude's AskUserQuestion, answered in place: one block per question, its options as choices, and Other for free text.
/// The questions scroll when they need more room than the pane can spare; Send stays pinned under them.
struct QuestionCard: View {
    @Environment(\.statusPalette) private var palette
    @Environment(\.textScale) private var textScale
    @EnvironmentObject private var store: SessionStore
    @ObservedObject var session: AgentSession
    let questions: [AgentQuestion]
    let openTerminal: () -> Void
    @State private var chosen: [String: Set<String>] = [:]
    @State private var other: [String: String] = [:]

    var body: some View {
        PinnedSend(share: 0.65, least: 240 * textScale) {
            ScrollView {
                questionList.background(GeometryReader {
                    Color.clear.preference(key: ListEnd.self, value: $0.frame(in: .named(ListEnd.space)).maxY)
                })
            }
            .coordinateSpace(name: ListEnd.space)
            .overlayPreferenceValue(ListEnd.self) { end in
                // Overlay scroll bars stay hidden until you scroll, so say when options are out of view.
                GeometryReader { port in
                    moreBelow.opacity(port.size.height > 8 && end - port.size.height > 1 ? 1 : 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                .allowsHitTesting(false)
            }
            VStack(spacing: 0) {
                Rectangle().fill(AgenticiousStyle.violet.opacity(0.2)).frame(height: 1)
                sendRow.padding(.horizontal, 20).padding(.vertical, 14)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(palette.color(.needsYou).opacity(0.6), lineWidth: 1.5))
    }

    private var questionList: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("\(session.agent.displayName) is asking", systemImage: "questionmark.bubble.fill")
                    .scaledFont(.headline).foregroundStyle(palette.foreground(.needsYou))
                Spacer()
                Button("Answer in terminal instead") {
                    session.releaseQuestion()
                    openTerminal()
                }
                .buttonStyle(AgenticiousButtonStyle(isPrimary: false, isCompact: true))
                .help("Shows Claude's own menu in the terminal.")
            }
            ForEach(questions) { question in block(question) }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var sendRow: some View {
        HStack {
            Text(isComplete ? "⌘ Return to send" : "Answer every question to send.").scaledFont(.caption).foregroundStyle(.secondary)
            Spacer()
            Button(questions.count == 1 ? "Send answer" : "Send answers", systemImage: "paperplane.fill") {
                store.answer(session, with: answers)
            }
            .buttonStyle(AgenticiousButtonStyle())
            .disabled(!isComplete)
            .keyboardShortcut(.return, modifiers: .command)
        }
    }

    private var moreBelow: some View {
        Text("↓ More below").scaledFont(.caption.weight(.semibold)).foregroundStyle(.black)
            .padding(.horizontal, 10).padding(.vertical, 4).background(palette.color(.needsYou), in: Capsule())
            .padding(8)
    }

    private func block(_ question: AgentQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !question.header.isEmpty {
                Text(question.header.uppercased())
                    .scaledFont(.system(size: 9, weight: .bold, design: .monospaced)).tracking(1).foregroundStyle(AgenticiousStyle.violet)
            }
            Text(question.text).scaledFont(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            if question.allowsMultiple {
                Text("Choose any that apply.").scaledFont(.caption).foregroundStyle(.secondary)
            }
            ForEach(question.options, id: \.self) { option in
                choice(option, in: question)
            }
            otherField(for: question)
        }
    }

    private func choice(_ option: AgentQuestion.Option, in question: AgentQuestion) -> some View {
        let isChosen = chosen[question.id, default: []].contains(option.label)
        return Button { toggle(option.label, in: question) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: question.allowsMultiple ? (isChosen ? "checkmark.square.fill" : "square")
                                                          : (isChosen ? "largecircle.fill.circle" : "circle"))
                    .foregroundStyle(isChosen ? AgenticiousStyle.lime : AgenticiousStyle.violet.opacity(0.7))
                VStack(alignment: .leading, spacing: 4) {
                    Text(option.label).scaledFont(.callout.weight(.semibold))
                    if !option.detail.isEmpty {
                        Text(option.detail).scaledFont(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(12)
            .foregroundStyle(isChosen ? AgenticiousStyle.lime : .primary)
            .background(isChosen ? AgenticiousStyle.lime.opacity(0.1) : AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(isChosen ? AgenticiousStyle.lime : AgenticiousStyle.violet.opacity(0.25)))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// Other is a choice of its own in a single-choice question, so typing in it replaces the picked option.
    private func otherField(for question: AgentQuestion) -> some View {
        TextField("Other: type your own answer", text: Binding(
            get: { other[question.id, default: ""] },
            set: { text in
                other[question.id] = text
                if !question.allowsMultiple, !text.isEmpty { chosen[question.id] = [] }
            }
        ), axis: .vertical)
        .lineLimit(1...4)
        .textFieldStyle(.plain)
        .padding(12)
        .background(AgenticiousStyle.ink, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AgenticiousStyle.violet.opacity(0.25)))
    }

    private func toggle(_ label: String, in question: AgentQuestion) {
        var picked = chosen[question.id, default: []]
        if question.allowsMultiple {
            if picked.contains(label) { picked.remove(label) } else { picked.insert(label) }
        } else {
            picked = [label]
            other[question.id] = ""
        }
        chosen[question.id] = picked
    }

    private var answers: [String: String] {
        Dictionary(uniqueKeysWithValues: questions.map { question in
            (question.text, question.answer(choosing: Array(chosen[question.id, default: []]), other: other[question.id, default: ""]))
        })
    }

    private var isComplete: Bool { answers.values.allSatisfy { !$0.isEmpty } }
}

/// How far down the question list ends, in its scroller's coordinates: past the scroller's height means more below.
private struct ListEnd: PreferenceKey {
    static let space = "question-list"
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The questions above, the Send row pinned below. The card is as tall as it needs, up to `share` of the height it is
/// offered, so the conversation keeps the rest; it never caps below `least`, and never takes more than it is offered.
struct PinnedSend: Layout {
    var share: CGFloat
    var least: CGFloat

    private func heights(_ width: CGFloat?, _ subviews: Subviews) -> (list: CGFloat, footer: CGFloat) {
        let ideal = ProposedViewSize(width: width, height: nil)
        return (subviews[0].sizeThatFits(ideal).height, subviews[1].sizeThatFits(ideal).height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let (list, footer) = heights(proposal.width, subviews)
        let cap = proposal.height.map { min($0, max(least, $0 * share)) } ?? .infinity
        return CGSize(width: proposal.width ?? subviews[1].sizeThatFits(.unspecified).width, height: min(list + footer, cap))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let footer = min(heights(bounds.width, subviews).footer, bounds.height)
        subviews[0].place(at: bounds.origin, proposal: ProposedViewSize(width: bounds.width, height: bounds.height - footer))
        subviews[1].place(at: CGPoint(x: bounds.minX, y: bounds.maxY - footer), proposal: ProposedViewSize(width: bounds.width, height: footer))
    }
}
