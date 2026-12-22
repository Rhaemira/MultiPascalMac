// Created by Amirali Yazdani on 11/03/26.
#if canImport(SwiftUI)
import AppKit
import Combine
import SwiftUI

/// App-owned accent palette. It intentionally does not read Color.accentColor,
/// which can resolve to the macOS-wide accent instead of this app's setting.
enum MPAccentColors {
    static func color(for rawValue: String?) -> Color {
        switch rawValue {
        case "Purple": return Color(red: 0.56, green: 0.34, blue: 0.94)
        case "Emerald": return Color(red: 0.10, green: 0.65, blue: 0.46)
        case "Rose": return Color(red: 0.90, green: 0.27, blue: 0.45)
        case "Amber": return Color(red: 0.90, green: 0.56, blue: 0.14)
        case "Graphite": return Color(red: 0.44, green: 0.48, blue: 0.54)
        default: return Color(red: 0.18, green: 0.46, blue: 0.98)
        }
    }
}

@MainActor
final class MPPreferences: ObservableObject {
    enum ApplicationAppearance: String, CaseIterable, Identifiable {
        case system = "System"
        case light = "Light"
        case dark = "Dark"
        var id: String { rawValue }
        var colorScheme: ColorScheme? {
            switch self {
            case .system: return nil
            case .light: return .light
            case .dark: return .dark
            }
        }
    }

    enum EditorTheme: String, CaseIterable, Identifiable {
        case xcodeDark = "Xcode Dark"
        case xcodeLight = "Xcode Light"
        case midnightGlass = "Midnight"
        case nord = "Nord"
        case dracula = "Dracula"
        case monokai = "Monokai"
        case solarizedDark = "Solarized Dark"
        case solarizedLight = "Solarized Light"
        var id: String { rawValue }
    }

    enum Accent: String, CaseIterable, Identifiable {
        case blue = "Blue"
        case purple = "Purple"
        case emerald = "Emerald"
        case rose = "Rose"
        case amber = "Amber"
        case graphite = "Graphite"
        var id: String { rawValue }
        var color: Color { MPAccentColors.color(for: rawValue) }
    }

    enum EditorFontFamily: String, CaseIterable, Identifiable {
        case sfMono = "SF Mono"
        case menlo = "Menlo"
        case monaco = "Monaco"
        case courierNew = "Courier New"
        var id: String { rawValue }

        /// PostScript names are used because AppKit's NSFont initializer expects
        /// a face name, not the family display name shown in Settings.
        var postScriptName: String {
            switch self {
            case .sfMono: return "SFMono-Regular"
            case .menlo: return "Menlo-Regular"
            case .monaco: return "Monaco"
            case .courierNew: return "CourierNewPSMT"
            }
        }
    }

    static let shared = MPPreferences()
    private let defaults = UserDefaults.standard

    @Published var appearance: ApplicationAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: "multipascal.appearance") }
    }
    @Published var editorTheme: EditorTheme {
        didSet { defaults.set(editorTheme.rawValue, forKey: "multipascal.editorTheme") }
    }
    @Published var accent: Accent {
        didSet { defaults.set(accent.rawValue, forKey: "multipascal.accent") }
    }
    @Published var editorFontFamily: EditorFontFamily {
        didSet { defaults.set(editorFontFamily.rawValue, forKey: "multipascal.editorFontFamily") }
    }
    @Published var editorFontSize: Double {
        didSet { defaults.set(editorFontSize, forKey: "multipascal.editorFontSize") }
    }

    var accentColor: Color { accent.color }

    static let minimumEditorFontSize = 10.0
    static let maximumEditorFontSize = 24.0
    static let defaultEditorFontSize = 13.0

    func increaseEditorFontSize() {
        editorFontSize = min(Self.maximumEditorFontSize, editorFontSize + 1)
    }

    func decreaseEditorFontSize() {
        editorFontSize = max(Self.minimumEditorFontSize, editorFontSize - 1)
    }

    func resetEditorFontSize() {
        editorFontSize = Self.defaultEditorFontSize
    }

    private init() {
        appearance = ApplicationAppearance(rawValue: defaults.string(forKey: "multipascal.appearance") ?? "System") ?? .system
        editorTheme = EditorTheme(rawValue: defaults.string(forKey: "multipascal.editorTheme") ?? "Xcode Dark") ?? .xcodeDark
        accent = Accent(rawValue: defaults.string(forKey: "multipascal.accent") ?? "Blue") ?? .blue
        editorFontFamily = EditorFontFamily(rawValue: defaults.string(forKey: "multipascal.editorFontFamily") ?? "SF Mono") ?? .sfMono
        let storedFontSize = defaults.object(forKey: "multipascal.editorFontSize") as? Double
        editorFontSize = min(Self.maximumEditorFontSize,
                             max(Self.minimumEditorFontSize, storedFontSize ?? Self.defaultEditorFontSize))
    }
}
#endif
