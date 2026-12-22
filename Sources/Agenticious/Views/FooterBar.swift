import SwiftUI

/// A thin bar along the bottom of the whole window, on every screen: small icons, each named by its tooltip.
struct FooterBar: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        HStack(spacing: 4) {
            HistoryButton()
            CleanupButton()
            if let count = store.workReport?.findings.count, count > 0 {
                FooterButton(title: "Work to review", detail: count == 1 ? "1 finding" : "\(count) findings",
                             count: count, tint: .primary) {
                    store.showsWorkReport = true
                } icon: {
                    Image(systemName: "doc.text.magnifyingglass")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .scaledFrame(height: 32)
        .background(AgenticiousStyle.ink)
        .overlay(alignment: .top) { Rectangle().fill(AgenticiousStyle.violet.opacity(0.25)).frame(height: 1) }
    }
}

private struct HistoryButton: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        let count = store.count(in: .finished)
        FooterButton(title: "History",
                     detail: count == 0 ? "No finished agents yet" : count == 1 ? "1 finished agent" : "\(count) finished agents",
                     isSelected: store.selection == .history) {
            store.selection = .history
        } icon: {
            Image(systemName: "clock.arrow.circlepath")
        }
    }
}

/// Always there, dimmed with nothing to review, so the icons beside it stay put.
struct CleanupButton: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        let count = store.cleanupProgress?.remaining ?? store.cleanupCount
        FooterButton(title: "Cleanup", detail: store.cleanupDetail, count: count,
                     tint: count > 0 || store.isCleaningUp ? .orange : .secondary,
                     isSelected: store.selection == .cleanup, action: store.showCleanup) {
            if store.isCleaningUp {
                ProgressView().controlSize(.small)
            } else {
                BroomIcon()
            }
        }
    }
}

extension SessionStore {
    /// What the Cleanup button's tooltip says after its name.
    var cleanupDetail: String {
        if let progress = cleanupProgress { return "\(progress.remaining) of \(progress.total) left" }
        if isCleaningUp { return "Cleaning up…" }
        switch cleanupCount {
        case 0: return "Nothing to review"
        case 1: return "1 command to review"
        case let count: return "\(count) commands to review"
        }
    }
}

/// An icon, with a number when there is one. The title and detail are its tooltip and what VoiceOver reads.
struct FooterButton<Icon: View>: View {
    let title: String
    let detail: String
    var count: Int?
    var tint: Color = .secondary
    var isSelected = false
    let action: () -> Void
    @ViewBuilder let icon: Icon
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                icon.scaledFrame(width: 18, height: 18)
                if let count { Text(count, format: .number).monospacedDigit() }
            }
            .scaledFont(.system(size: 12, weight: .semibold))
            .foregroundStyle(isSelected ? AgenticiousStyle.lime : tint)
            .padding(.horizontal, 7)
            .scaledFrame(height: 24)
            .background(AgenticiousStyle.violet.opacity(isSelected ? 0.2 : isHovered ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .tooltip("\(title) · \(detail)")
        .accessibilityLabel(title)
        .accessibilityValue(detail)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// SF Symbols has no broom, so the app draws its own. It takes the color of the text around it and grows with the text.
struct BroomIcon: View {
    var size: CGFloat = 17

    var body: some View {
        BroomShape().fill(style: FillStyle(eoFill: true)).scaledFrame(width: size, height: size).accessibilityHidden(true)
    }
}

private struct BroomShape: Shape {
    /// Drawn upright on a unit square, then tilted so it sweeps down to the left.
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addRoundedRect(in: CGRect(x: 0.45, y: -0.14, width: 0.10, height: 0.60), cornerSize: CGSize(width: 0.05, height: 0.05))
        path.addRoundedRect(in: CGRect(x: 0.34, y: 0.50, width: 0.32, height: 0.11), cornerSize: CGSize(width: 0.03, height: 0.03))
        path.move(to: CGPoint(x: 0.33, y: 0.66))
        path.addLine(to: CGPoint(x: 0.67, y: 0.66))
        path.addQuadCurve(to: CGPoint(x: 0.82, y: 1.10), control: CGPoint(x: 0.70, y: 0.92))
        path.addLine(to: CGPoint(x: 0.18, y: 1.10))
        path.addQuadCurve(to: CGPoint(x: 0.33, y: 0.66), control: CGPoint(x: 0.30, y: 0.92))
        path.closeSubpath()
        // The gaps between the bristles: even-odd filling cuts them out.
        for x in [0.38, 0.56] {
            path.addRect(CGRect(x: x, y: 0.84, width: 0.06, height: 0.26))
        }
        let tilted = path.applying(CGAffineTransform(rotationAngle: .pi / 4))
        let bounds = tilted.boundingRect
        let scale = min(rect.width / bounds.width, rect.height / bounds.height)
        return tilted.applying(CGAffineTransform(translationX: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: scale).translatedBy(x: -bounds.midX, y: -bounds.midY))
    }
}
