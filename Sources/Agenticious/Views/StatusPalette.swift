import SwiftUI

enum StatusSwatch: Int, CaseIterable {
    case softGray = 0xACA9BB, gray = 0x93939B, purple = 0xC27DF5, blue = 0x76B6FF
    case teal = 0x5AC8C4, green = 0x63D882, lime = 0xB8F261, yellow = 0xFFDA66
    case orange = 0xFF9F43, red = 0xFF706C, pink = 0xFF8AC6, brown = 0xCA9F79

    var name: String { self == .softGray ? "Soft gray" : String(describing: self).capitalized }
}

extension StatusKind {
    var symbol: String {
        switch self {
        case .working: "gearshape.fill"
        case .ready: "bubble.left.fill"
        case .needsYou: "hand.raised.fill"
        case .permissionRequired: "lock.shield.fill"
        case .waiting: "hourglass"
        case .yourTurn: "arrowshape.turn.up.left.fill"
        case .done: "checkmark"
        case .ended: "stop.fill"
        case .starting: "play.fill"
        case .paused: "pause.fill"
        case .interrupted: "bolt.fill"
        case .notStarted: "exclamationmark.triangle.fill"
        case .failed: "xmark"
        case .exited: "rectangle.portrait.and.arrow.right"
        }
    }

    var defaultRGB: Int {
        switch self {
        case .working: StatusSwatch.purple.rawValue
        case .ready: StatusSwatch.lime.rawValue
        case .needsYou, .permissionRequired: StatusSwatch.orange.rawValue
        case .waiting: StatusSwatch.teal.rawValue
        case .yourTurn: StatusSwatch.blue.rawValue
        case .done: StatusSwatch.green.rawValue
        case .ended, .starting, .exited: StatusSwatch.gray.rawValue
        case .paused, .interrupted: StatusSwatch.brown.rawValue
        case .notStarted, .failed: StatusSwatch.red.rawValue
        }
    }
}

struct StatusPalette: RawRepresentable, Equatable {
    static let key = "statusColors"
    private var overrides: [String: Int] = [:]

    init() {}

    init?(rawValue: String) {
        guard let saved = try? JSONDecoder().decode([String: Int].self, from: Data(rawValue.utf8)) else { return nil }
        overrides = saved.filter { StatusKind(rawValue: $0.key) != nil && (0...0xFFFFFF).contains($0.value) }
    }

    var rawValue: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return String(decoding: (try? encoder.encode(overrides)) ?? Data(), as: UTF8.self)
    }

    subscript(kind: StatusKind) -> Int {
        get { overrides[kind.rawValue] ?? kind.defaultRGB }
        set { overrides[kind.rawValue] = newValue == kind.defaultRGB ? nil : newValue }
    }

    func color(_ kind: StatusKind) -> Color { Color(rgb: self[kind]) }

    func foreground(_ kind: StatusKind) -> Color {
        let color = color(kind)
        let rgb = color.resolve(in: EnvironmentValues())
        // Keep text legible on the dark panels even when a custom swatch is nearly black.
        let luminance = 0.2126 * rgb.linearRed + 0.7152 * rgb.linearGreen + 0.0722 * rgb.linearBlue
        return luminance < 0.26 ? .primary : color
    }
}

extension Color {
    init(rgb: Int) {
        func channel(_ shift: Int) -> Double { Double((rgb >> shift) & 255) / 255 }
        self.init(.sRGB, red: channel(16), green: channel(8), blue: channel(0))
    }

    var statusRGB: Int {
        let rgb = resolve(in: EnvironmentValues())
        func byte(_ channel: Float) -> Int { Int((min(1, max(0, channel)) * 255).rounded()) }
        return byte(rgb.red) << 16 | byte(rgb.green) << 8 | byte(rgb.blue)
    }
}

extension EnvironmentValues {
    @Entry var statusPalette = StatusPalette()
}
