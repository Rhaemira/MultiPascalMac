// Created by Amirali Yazdani on 11/03/26.
#if canImport(SwiftUI)
import SwiftUI

struct SettingsView: View {
    @ObservedObject var preferences: MPPreferences
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Settings").font(.title2.weight(.semibold))
                    Text("Personalize the workspace. Changes are saved automatically.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }

            GroupBox("Application appearance") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Appearance", selection: $preferences.appearance) {
                        ForEach(MPPreferences.ApplicationAppearance.allCases) { choice in
                            Text(choice.rawValue).tag(choice)
                        }
                    }
                    .pickerStyle(.segmented)
                    Picker("Accent color", selection: $preferences.accent) {
                        ForEach(MPPreferences.Accent.allCases) { accent in
                            HStack(spacing: 6) {
                                Circle().fill(accent.color).frame(width: 9, height: 9)
                                Text(accent.rawValue)
                            }
                            .tag(accent)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .padding(.top, 5)
            }

            GroupBox("Source editor") {
                VStack(alignment: .leading, spacing: 12) {
                    Picker("Editor theme", selection: $preferences.editorTheme) {
                        ForEach(MPPreferences.EditorTheme.allCases) { theme in
                            Text(theme.rawValue).tag(theme)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 10) {
                        Text("Font")
                            .frame(width: 84, alignment: .leading)
                        Picker("Editor font", selection: $preferences.editorFontFamily) {
                            ForEach(MPPreferences.EditorFontFamily.allCases) { family in
                                Text(family.rawValue).tag(family)
                            }
                        }
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                    }

                    HStack(spacing: 10) {
                        Text("Font size")
                            .frame(width: 84, alignment: .leading)
                        Slider(value: $preferences.editorFontSize,
                               in: MPPreferences.minimumEditorFontSize...MPPreferences.maximumEditorFontSize,
                               step: 1)
                        Text("\(Int(preferences.editorFontSize)) pt")
                            .monospacedDigit()
                            .frame(width: 48, alignment: .trailing)
                        Button("Reset") {
                            preferences.editorFontFamily = .sfMono
                            preferences.resetEditorFontSize()
                        }
                        .controlSize(.small)
                        .help("Restore the default editor font and size")
                    }
                    editorPreview
                }
                .padding(.top, 5)
            }

            HStack(spacing: 8) {
                Image(systemName: "info.circle").foregroundStyle(.secondary)
                Text("The app accent is independent from your Mac's system accent. Editor theme, font family and font size are saved separately from the app appearance. Use ⌘+ and ⌘− to resize the editor text; ⌘0 resets its size.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(22)
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(preferences.appearance.colorScheme)
        .tint(preferences.accentColor)
    }

    private var editorPreview: some View {
        let palette = EditorPreviewPalette(theme: preferences.editorTheme)
        return VStack(alignment: .leading, spacing: 3) {
            Text("FORALL i := 1 TO 8 DO")
                .foregroundStyle(palette.keyword)
            Text("  a[i] := i * i;")
                .foregroundStyle(palette.foreground)
            Text("  writeln('ready');")
                .foregroundStyle(palette.string)
        }
        .font(.custom(preferences.editorFontFamily.postScriptName,
                      size: CGFloat(preferences.editorFontSize)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(palette.background, in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(palette.foreground.opacity(0.15)))
        .animation(.easeInOut(duration: 0.15), value: preferences.editorTheme)
    }
}

private struct EditorPreviewPalette {
    let theme: MPPreferences.EditorTheme
    var background: Color {
        switch theme {
        case .xcodeDark: return Color(red: 0.12, green: 0.13, blue: 0.16)
        case .xcodeLight: return Color(red: 0.98, green: 0.98, blue: 0.99)
        case .monokai: return Color(red: 0.16, green: 0.16, blue: 0.14)
        case .solarizedDark: return Color(red: 0.00, green: 0.17, blue: 0.21)
        }
    }
    var foreground: Color {
        switch theme {
        case .xcodeDark: return Color(red: 0.88, green: 0.89, blue: 0.92)
        case .xcodeLight: return Color(red: 0.18, green: 0.19, blue: 0.22)
        case .monokai: return Color(red: 0.97, green: 0.96, blue: 0.90)
        case .solarizedDark: return Color(red: 0.51, green: 0.58, blue: 0.59)
        }
    }
    var keyword: Color {
        switch theme {
        case .monokai: return Color(red: 0.98, green: 0.15, blue: 0.39)
        case .solarizedDark: return Color(red: 0.52, green: 0.60, blue: 0.00)
        default: return Color(red: 0.75, green: 0.49, blue: 0.94)
        }
    }
    var string: Color {
        switch theme {
        case .monokai: return Color(red: 0.90, green: 0.86, blue: 0.45)
        case .solarizedDark: return Color(red: 0.16, green: 0.63, blue: 0.60)
        default: return Color(red: 0.40, green: 0.75, blue: 0.55)
        }
    }
}
#endif
