import SwiftUI
import Combine

struct MessageComposer<Actions: View>: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isFocused = false
    @Bindable var draft: MessageDraft
    let voiceOverLabel: String
    var placeholder = ""
    var minHeight: CGFloat = 54
    var maxHeight: CGFloat = 160
    var focusOnAppear = false
    /// Without a box of its own, for a pane whose whole bottom edge is the composer.
    var isFlat = false
    var replacements: AnyPublisher<String, Never>?
    /// The text area's own height, for a caller that sizes it to the room it has.
    var onEditorHeightChange: ((CGFloat) -> Void)?
    let onSubmit: () -> Void
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        VStack(spacing: 0) {
            SnippetEditor(text: $draft.text, placeholder: placeholder, font: .systemFont(ofSize: 14),
                          minHeight: minHeight, maxHeight: maxHeight, focusOnAppear: focusOnAppear,
                          focusRequested: $draft.focusRequested, onFocusChange: isFlat ? { isFocused = $0 } : nil,
                          replacements: replacements, onPasteImages: { draft.images += $0 }, onSubmit: onSubmit)
                .onHeightChange { onEditorHeightChange?($0) }
                .accessibilityLabel(voiceOverLabel)
                .padding(.horizontal, 4)
            Group {
                if !draft.images.isEmpty {
                    ImageAttachmentStrip(images: $draft.images, thumbnailSize: 56)
                }
                if !draft.files.isEmpty { attachments }
            }
            .padding(.horizontal, 14).padding(.bottom, 6)
            controls
        }
        .background {
            if isFlat {
                RoundedRectangle(cornerRadius: 12)
                    .fill(AgenticiousStyle.violet.opacity(0.035))
                    .strokeBorder(AgenticiousStyle.violet.opacity(0.5))
                    .padding(4)
                    .opacity(isFocused ? 1 : 0)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: isFocused)
            } else {
                RoundedRectangle(cornerRadius: 16).fill(AgenticiousStyle.panel)
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            }
        }
        .overlay { if !isFlat { RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(0.16)) } }
    }

    private var controls: some View {
        HStack(spacing: 14) {
            Button(action: attachFiles) {
                Image(systemName: "plus").scaledFont(.system(size: 15, weight: .medium))
                    .frame(width: 32, height: 32).contentShape(Circle())
            }
            .foregroundStyle(.secondary)
            .accessibilityLabel("Attach files").help("Attach files by local path")
            Spacer()
            actions()
        }
        .buttonStyle(.plain)
        .padding([.horizontal, .bottom], 8)
    }

    private var attachments: some View {
        ScrollView(.horizontal) {
            HStack {
                ForEach(draft.files, id: \.self) { file in
                    HStack(spacing: 6) {
                        Label(file.lastPathComponent, systemImage: "doc")
                            .lineLimit(1).truncationMode(.middle).frame(maxWidth: 200)
                        Button("Remove \(file.lastPathComponent)", systemImage: "xmark.circle.fill") {
                            draft.remove(file)
                        }
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                    }
                    .scaledFont(.callout).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(AgenticiousStyle.violet.opacity(0.15), in: Capsule())
                    .help(file.path)
                }
            }
        }
    }

    private func attachFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.prompt = "Attach"
        NSApp.activateForChildWindow()
        if panel.runModal() == .OK { draft.attach(panel.urls) }
    }
}

struct ComposerSendButton: View {
    let label: String
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up").scaledFont(.system(size: 15, weight: .semibold))
                .foregroundStyle(isEnabled ? AgenticiousStyle.ink : Color.secondary)
                .frame(width: 32, height: 32)
                .background(isEnabled ? AgenticiousStyle.lime : Color.white.opacity(0.1), in: Circle())
        }
        .disabled(!isEnabled)
        .accessibilityLabel(label).help("\(label) (Return)")
    }
}
