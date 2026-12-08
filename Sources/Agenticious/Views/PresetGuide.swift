import SwiftUI

/// What presets are and how one runs, in Task presets and in the welcome guide.
struct PresetGuide: View {
    private static let steps: [(symbol: String, title: String, detail: String)] = [
        ("square.stack", "Pick a preset when you summon",
         "Each card at the top of the Summon sheet is a preset. Custom task sends exactly what you type; Chat is for questions and research, without a worktree."),
        ("character.cursor.ibeam", "Type the task input",
         "A ticket, a PR link or a few words. It takes the place of {{input}} in the preset's prompt (or goes after it) and becomes the agent's card title."),
        ("sparkles", "The agent gets the whole prompt",
         "Attached skills are added, and the agent you picked starts in the workspace you chose. Edit a preset to see the full prompt it sends."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("A preset is a mission you run often, saved once: a prompt, a card title, skills to attach and an optional shortcut.")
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
            Text("Give a preset a shortcut to open it from any app. Changes apply to new agents; running ones keep their prompt.")
                .scaledFont(.caption).foregroundStyle(AgenticiousStyle.violet)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
