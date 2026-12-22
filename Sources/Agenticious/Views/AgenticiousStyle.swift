import SwiftUI

enum AgenticiousStyle {
    static func usageColor(usedPercent: Double) -> Color {
        usedPercent >= 90 ? .red : usedPercent >= 70 ? .orange : lime
    }

    private static var palette: ThemePalette { ThemeStore.shared.theme.palette }
    static var ink: Color { palette.ink }
    static var panel: Color { palette.panel }
    static var lime: Color { palette.lime }
    static var violet: Color { palette.violet }
    static var coral: Color { palette.coral }
    static var raised: Color { palette.raised }
    static var sunken: Color { palette.sunken }
    static var field: Color { palette.field }
    static var nsText: NSColor { palette.nsText }
}

struct ControlRoomHero: View {
    let isEmpty: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("THE CONTROL ROOM", systemImage: "sparkles")
                .scaledFont(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(2)
                .foregroundStyle(AgenticiousStyle.lime)
            Text(isEmpty ? "Let's raise\nsome agents." : "Beautiful chaos.\nUnder control.")
                .scaledFont(.system(size: 36, weight: .black, design: .rounded))
                .tracking(-1.2)
                .fixedSize(horizontal: true, vertical: false)
            Text("Big ideas. Strange powers. Work getting done.")
                .scaledFont(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(30)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            LinearGradient(colors: [AgenticiousStyle.panel, AgenticiousStyle.violet.opacity(0.16)],
                           startPoint: .leading, endPoint: .bottomTrailing)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .overlay(RoundedRectangle(cornerRadius: 24).stroke(AgenticiousStyle.violet.opacity(0.35)))
    }
}

struct DashboardMetric: View {
    let title: String
    let value: Int
    let color: Color

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text("\(value)")
                .scaledFont(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
            Text(title)
                .scaledFont(.system(size: 8, weight: .bold, design: .monospaced))
                .tracking(0.5)
                .foregroundStyle(.secondary)
        }
        .fixedSize()
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 7).padding(.vertical, 7)
        .background(AgenticiousStyle.panel, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(color.opacity(0.25)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value) \(title.lowercased())")
    }
}

struct AgenticiousButtonStyle: ButtonStyle {
    var isPrimary = true
    var isCompact = false
    /// What a primary button is filled with: coral for one that deletes.
    var tint = AgenticiousStyle.lime
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(.system(size: 13, weight: .semibold))
            .padding(.horizontal, isCompact ? 10 : 18)
            .padding(.vertical, isCompact ? 6 : 11)
            .foregroundStyle(isPrimary ? AgenticiousStyle.ink : Color.primary)
            .background(isPrimary ? tint : AgenticiousStyle.panel, in: Capsule())
            .overlay(Capsule().stroke(isPrimary ? Color.clear : AgenticiousStyle.violet.opacity(0.4)))
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}

/// Small secondary actions beside the status pill, like Archive. A tint colours the text and fill; none is plain gray.
struct PillButtonStyle: ButtonStyle {
    var tint: Color?
    var fillsWidth = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaledFont(.system(size: 10, weight: .semibold))
            .lineLimit(1)
            .fixedSize(horizontal: !fillsWidth, vertical: true)
            .frame(maxWidth: fillsWidth ? .infinity : nil)
            .padding(.horizontal, 8).padding(.vertical, 5)
            .foregroundStyle(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
            .background((tint ?? .gray).opacity(0.15), in: Capsule())
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}
