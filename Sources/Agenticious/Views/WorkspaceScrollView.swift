import SwiftUI

struct WorkspaceScrollView<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var list
    @State private var page = Page()
    private let controlHeight: CGFloat = 20

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content
                    .id(list)
                    .onGeometryChange(for: Page.self) { geometry in
                        Page(visible: geometry.bounds(of: .scrollView) ?? .zero, height: geometry.size.height)
                    } action: { page = $0 }
            }
            .scrollIndicators(.never, axes: .vertical)
            .padding(.vertical, controlHeight)
            .overlay(alignment: .top) { control(.top, proxy: proxy) }
            .overlay(alignment: .bottom) { control(.bottom, proxy: proxy) }
        }
    }

    @ViewBuilder
    private func control(_ edge: VerticalEdge, proxy: ScrollViewProxy) -> some View {
        if let anchor = page.anchor(toward: edge) {
            let up = edge == .top
            let label = up ? "Scroll workspaces up" : "Scroll workspaces down"
            ZStack(alignment: up ? .top : .bottom) {
                LinearGradient(colors: [AgenticiousStyle.ink, .clear],
                               startPoint: up ? .top : .bottom, endPoint: up ? .bottom : .top)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                        proxy.scrollTo(list, anchor: anchor)
                    }
                } label: {
                    Image(systemName: up ? "chevron.up" : "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .frame(width: 42, height: controlHeight)
                        .background(AgenticiousStyle.panel, in: Capsule())
                        .overlay(Capsule().stroke(AgenticiousStyle.violet.opacity(0.55)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .help(label)
            }
            .frame(height: controlHeight + 24)
        }
    }

    private struct Page: Equatable {
        var visible: CGRect = .zero
        var height: CGFloat = 0

        func anchor(toward edge: VerticalEdge) -> UnitPoint? {
            let overflow = height - visible.height
            guard visible.height > 0, overflow > 0 else { return nil }
            let up = edge == .top
            guard up ? visible.minY > 0.5 : visible.maxY < height - 0.5 else { return nil }
            // Aligning the same fraction of the list and viewport scrolls that fraction of the overflow.
            let target = visible.minY + visible.height * (up ? -0.8 : 0.8)
            return UnitPoint(x: 0.5, y: min(1, max(0, target / overflow)))
        }
    }
}
