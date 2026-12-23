import AppKit
import SwiftUI

/// Whether you are at the end of a conversation, where it follows new entries, or reading further up.
/// A class, so noting each scroll never redraws the conversation.
@MainActor
final class LatestFollower {
    /// Being this close to the end, about two lines of text, counts as being there.
    static let slack: CGFloat = 40

    private(set) var isAtLatest = true

    func userScrolled(hiddenBelow: CGFloat) { isAtLatest = hiddenBelow <= Self.slack }

    /// Starts over at the latest entry, as when another conversation opens.
    func reset() { isAtLatest = true }
}

/// Goes behind a scroll view's content and reports how much is out of sight below, each time the person scrolls.
/// The position alone can't tell who scrolled: a lazy stack also moves it, up included, while it lays out new rows.
struct UserScrollReader: NSViewRepresentable {
    let onScroll: @MainActor (_ hiddenBelow: CGFloat) -> Void

    func makeNSView(context: Context) -> ReaderView { ReaderView() }
    func updateNSView(_ view: ReaderView, context: Context) { view.onScroll = onScroll }

    final class ReaderView: NSView {
        var onScroll: (@MainActor (CGFloat) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard let scroller = enclosingScrollView else { return }
            for name in [NSScrollView.didLiveScrollNotification, NSScrollView.didEndLiveScrollNotification] {
                center.addObserver(self, selector: #selector(scrolled), name: name, object: scroller)
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        @objc private func scrolled(_ notification: Notification) {
            guard let scroller = enclosingScrollView, let content = scroller.documentView else { return }
            onScroll?(content.frame.height - scroller.contentView.bounds.maxY)
        }
    }
}
