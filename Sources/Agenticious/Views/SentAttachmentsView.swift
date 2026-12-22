import AppKit
import ImageIO
import SwiftUI

/// The images and files you sent with a message, under its text.
struct SentAttachmentsView: View {
    let attachments: SentAttachments

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !attachments.images.isEmpty {
                AttachmentRow {
                    ForEach(Array(attachments.images.enumerated()), id: \.offset) { _, url in SentImage(url: url) }
                }
            }
            if !attachments.files.isEmpty {
                AttachmentRow {
                    ForEach(Array(attachments.files.enumerated()), id: \.offset) { _, file in
                        Button { SafeLink.reveal(file.path) } label: {
                            Label(file.lastPathComponent, systemImage: "doc")
                                .lineLimit(1).truncationMode(.middle).frame(maxWidth: 240)
                                .attachmentPill()
                        }
                        .buttonStyle(.plain).linkCursor()
                        .help("Show in Finder: \(file.path)")
                    }
                }
            }
        }
    }
}

/// As wide as what's in it, and scrolls only when that doesn't fit. A scroll view alone would stretch the bubble.
private struct AttachmentRow<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        let row = HStack(spacing: 8) { content }.padding(1).fixedSize(horizontal: true, vertical: false)
        ViewThatFits(in: .horizontal) {
            row
            ScrollView(.horizontal) { row }.scrollIndicators(.hidden)
        }
    }
}

private struct SentImage: View {
    let url: URL?
    @State private var thumbnail: NSImage?
    @State private var isMissing = false

    var body: some View {
        Group {
            if let url, let thumbnail {
                // Only a file that was just read as an image gets here, so opening it can't run anything.
                Button { NSWorkspace.shared.open(url) } label: {
                    Image(nsImage: thumbnail).resizable().scaledToFill()
                        .scaledFrame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(AgenticiousStyle.violet.opacity(0.3)))
                }
                .buttonStyle(.plain).linkCursor()
                .help("Open image").accessibilityLabel("Attached image")
            } else if url == nil || isMissing {
                Label("Image", systemImage: "photo").attachmentPill()
                    .help("The saved copy of this image is no longer available.")
            } else {
                RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)).scaledFrame(width: 72, height: 72)
                    .accessibilityHidden(true)
            }
        }
        .task(id: url) {
            guard let url else { return }
            let image = await Task.detached(priority: .utility) { Self.thumbnail(of: url) }.value
            guard !Task.isCancelled else { return }
            thumbnail = image.map { NSImage(cgImage: $0, size: .zero) }
            isMissing = image == nil
        }
    }

    private nonisolated static func thumbnail(of url: URL) -> CGImage? {
        guard ["png", "jpg", "jpeg", "gif", "webp"].contains(url.pathExtension.lowercased()),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 400
        ] as CFDictionary)
    }
}

private extension View {
    func attachmentPill() -> some View {
        scaledFont(.callout).padding(.horizontal, 10).padding(.vertical, 5)
            .background(AgenticiousStyle.violet.opacity(0.15), in: Capsule())
    }
}
