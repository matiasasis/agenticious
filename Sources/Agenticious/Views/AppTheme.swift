import AppKit
import Observation
import SwiftTerm
import SwiftUI

/// The app's looks. Each is dark: the app draws itself in dark mode whatever the Mac uses.
enum AppTheme: String, CaseIterable, Identifiable {
    case agenticious, blackfox

    var id: String { rawValue }

    var title: String {
        switch self {
        case .agenticious: "Agenticious"
        case .blackfox: "BlackFox"
        }
    }

    var palette: ThemePalette {
        switch self {
        case .agenticious: .agenticious
        case .blackfox: .blackfox
        }
    }
}

struct ThemePalette {
    /// The page, and the panels on it.
    let ink: SwiftUI.Color
    let panel: SwiftUI.Color
    /// The main accent (buttons, what's selected), the second one (links, outlines) and the one for trouble.
    let lime: SwiftUI.Color
    let violet: SwiftUI.Color
    let coral: SwiftUI.Color
    /// Behind a command, behind what it printed, and behind what you write.
    let raised: SwiftUI.Color
    let sunken: SwiftUI.Color
    let field: SwiftUI.Color
    /// Nil keeps the system's own text color.
    let text: SwiftUI.Color?
    let terminal: TerminalColors

    var nsText: NSColor { text.map { NSColor($0) } ?? .labelColor }

    static let agenticious = ThemePalette(
        ink: Color(red: 0.055, green: 0.045, blue: 0.09), panel: Color(red: 0.10, green: 0.08, blue: 0.15),
        lime: Color(red: 0.72, green: 0.95, blue: 0.38), violet: Color(red: 0.76, green: 0.49, blue: 0.96),
        coral: Color(red: 0.98, green: 0.56, blue: 0.50),
        raised: Color(red: 0.10, green: 0.08, blue: 0.15), sunken: .black.opacity(0.22), field: .black.opacity(0.35),
        text: nil, terminal: .standard)

    /// Inspired by "BlackFox" for Zed by Matěj Černý, https://github.com/matejcerny/BlackFoxZed,
    /// with darker backgrounds, brighter text and deeper accents for more contrast.
    static let blackfox = ThemePalette(
        ink: Color(rgb: 0x0B0C0E), panel: Color(rgb: 0x15171A),
        lime: Color(rgb: 0x7FD6BF), violet: Color(rgb: 0x82B8F0), coral: Color(rgb: 0xE88787),
        raised: Color(rgb: 0x1D2024), sunken: Color(rgb: 0x101214), field: Color(rgb: 0x050607),
        text: Color(rgb: 0xDCE6F0),
        terminal: TerminalColors(background: NSColor(Color(rgb: 0x08090B)), text: NSColor(Color(rgb: 0xDCE6F0)), ansi: [
            0x45475A, 0xE88787, 0x7FD6BF, 0xF9E2AF, 0x89B4FA, 0xF5C2E7, 0xB4BEFE, 0xCDD6F4,
            0xA6ADC8, 0xE88787, 0x7FD6BF, 0xF9E2AF, 0x89B4FA, 0xF5C2E7, 0xB4BEFE, 0xBAC2DE]))
}

struct TerminalColors {
    let background: NSColor
    let text: NSColor
    /// The 16 colors programs ask for by number.
    let ansi: [Int]

    private static let gray = NSColor(deviceRed: 35389 / 65535, green: 35389 / 65535, blue: 35389 / 65535, alpha: 1)

    /// What SwiftTerm starts with; it doesn't share its own list, and going back to this theme needs it.
    static let standard = TerminalColors(background: NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1), text: gray, ansi: [
        0x000000, 0x990001, 0x00A603, 0x999900, 0x0300B2, 0xB200B2, 0x00A5B2, 0xBFBFBF,
        0x8A898A, 0xE50001, 0x00D800, 0xE5E500, 0x0700FE, 0xE500E5, 0x00E5E5, 0xE5E5E5])
}

/// The chosen theme. Views that read a color while drawing are redrawn when it changes.
@Observable
final class ThemeStore {
    static let key = "appTheme"
    static let shared = ThemeStore()

    @ObservationIgnored private let defaults: UserDefaults
    var theme: AppTheme { didSet { defaults.set(theme.rawValue, forKey: Self.key) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        theme = defaults.string(forKey: Self.key).flatMap(AppTheme.init) ?? .agenticious
    }
}

extension EnvironmentValues {
    /// For AppKit views, which redraw when their environment changes. SwiftUI views read `AgenticiousStyle`.
    @Entry var appTheme = AppTheme.agenticious
}

extension View {
    /// Applies the chosen theme below, live. For the root of each window, beside `textScaled()`.
    func themed() -> some View { modifier(ThemeRoot()) }
}

private struct ThemeRoot: ViewModifier {
    func body(content: Content) -> some View {
        let theme = ThemeStore.shared.theme
        content.environment(\.appTheme, theme)
            .foregroundStyle(theme.palette.text.map(AnyShapeStyle.init) ?? AnyShapeStyle(.foreground))
    }
}

extension AgentTerminalView {
    func apply(_ colors: TerminalColors) {
        guard nativeBackgroundColor != colors.background || nativeForegroundColor != colors.text else { return }
        nativeBackgroundColor = colors.background
        nativeForegroundColor = colors.text
        layer?.backgroundColor = colors.background.cgColor
        installColors(colors.ansi.map { rgb in
            func channel(_ shift: Int) -> UInt16 { UInt16((rgb >> shift) & 255) * 257 }
            return SwiftTerm.Color(red: channel(16), green: channel(8), blue: channel(0))
        })
    }
}

/// The theme choices, each shown as a small conversation in its own colors.
struct ThemePicker: View {
    private let store = ThemeStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Theme")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { choices }
                VStack(alignment: .leading, spacing: 12) { choices }
            }
            Text("Changes the colors of the whole app and of agents’ terminals. BlackFox is inspired by the Zed theme by Matěj Černý.")
                .scaledFont(.caption).foregroundStyle(.secondary)
        }
    }

    private var choices: some View {
        ForEach(AppTheme.allCases) { theme in
            let chosen = store.theme == theme
            Button { store.theme = theme } label: {
                VStack(alignment: .leading, spacing: 8) {
                    ThemePreview(palette: theme.palette).overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(chosen ? AgenticiousStyle.lime : SwiftUI.Color.primary.opacity(0.15), lineWidth: chosen ? 2 : 1))
                    Label(theme.title + (theme == .agenticious ? " (default)" : ""), systemImage: chosen ? "checkmark.circle.fill" : "circle")
                        .scaledFont(.callout)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(theme.title).accessibilityAddTraits(chosen ? .isSelected : [])
        }
    }
}

private struct ThemePreview: View {
    let palette: ThemePalette

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            bar(120, text)
            VStack(alignment: .leading, spacing: 0) {
                bar(130, text).padding(7).frame(maxWidth: .infinity, alignment: .leading).background(palette.raised)
                bar(80, text.opacity(0.6)).padding(7).frame(maxWidth: .infinity, alignment: .leading).background(palette.sunken)
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            HStack(spacing: 6) { bar(50, palette.violet); bar(34, palette.lime); bar(24, palette.coral) }
            bar(90, text).padding(7).frame(maxWidth: .infinity, alignment: .leading)
                .background(palette.field, in: RoundedRectangle(cornerRadius: 4))
        }
        .padding(12).frame(width: 200)
        .background(palette.ink, in: RoundedRectangle(cornerRadius: 8))
    }

    private var text: SwiftUI.Color { palette.text ?? .white.opacity(0.85) }

    private func bar(_ width: CGFloat, _ color: SwiftUI.Color) -> some View {
        Capsule().fill(color).frame(width: width, height: 5)
    }
}
