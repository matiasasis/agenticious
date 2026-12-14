import SwiftUI

/// What presets are and how one runs, in Task presets and in the welcome guide.
struct PresetGuide: View {
    private static let steps: [(symbol: String, title: String, detail: String)] = [
        ("square.stack", "Pick a preset",
         "When you summon an agent, the presets are the buttons at the top. Custom task sends exactly what you write. Choose Task for a job the agent can finish or Ongoing to keep working together until you end the session."),
        ("character.cursor.ibeam", "Add the details",
         "Paste a ticket, a link or a few words. They're added to the preset's saved instructions (where it says {{input}}) and name the agent's card."),
        ("sparkles", "The agent gets to work",
         "It receives the full instructions, plus any skills (extra how-to guides) attached to the preset. Edit a preset and open Preview the full prompt to see exactly what it sends."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("A preset is a saved set of instructions for a job you do often, like reviewing a pull request. Instead of explaining the job every time, you pick the preset and add the details.")
                .scaledFont(.callout)
            ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: step.symbol)
                        .foregroundStyle(AgenticiousStyle.lime)
                        .scaledFrame(width: 32, height: 32)
                        .background(AgenticiousStyle.lime.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(index + 1). \(step.title)").scaledFont(.callout.weight(.semibold))
                        Text(step.detail).scaledFont(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Text("In Settings → Shortcuts, pair a preset with a project and an agent to open it from any app. Editing a preset only changes agents you start afterwards.")
                .scaledFont(.caption).foregroundStyle(AgenticiousStyle.violet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
