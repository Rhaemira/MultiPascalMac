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

                    HStack(spacing: 10) {
                        Text("Accent")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Spacer()
                        HStack(spacing: 10) {
                            ForEach(MPPreferences.Accent.allCases) { accent in
                                Button {
                                    preferences.accent = accent
                                } label: {
                                    ZStack {
                                        Circle()
                                            .fill(accent.color)
                                            .frame(width: 22, height: 22)
                                        if preferences.accent == accent {
                                            Circle()
                                                .strokeBorder(Color.white, lineWidth: 2)
                                                .frame(width: 22, height: 22)
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 10, weight: .bold))
                                                .foregroundStyle(.white)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)
                                .help(accent.rawValue)
                                .accessibilityLabel(accent.rawValue)
                            }
                        }
                    }
                }
                .padding(.top, 5)
            }

            GroupBox("Source editor") {
                VStack(alignment: .leading, spacing: 12) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 8)], spacing: 8) {
                        ForEach(MPPreferences.EditorTheme.allCases) { theme in
                            let palette = MPCodePalette(theme: theme)
                            let selected = preferences.editorTheme == theme
                            Button {
                                preferences.editorTheme = theme
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 4) {
                                        Circle().fill(Color(nsColor: palette.keyword)).frame(width: 7, height: 7)
                                        Circle().fill(Color(nsColor: palette.builtin)).frame(width: 7, height: 7)
                                        Circle().fill(Color(nsColor: palette.string)).frame(width: 7, height: 7)
                                        Spacer()
                                        if selected {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 11))
                                                .foregroundStyle(preferences.accentColor)
                                        }
                                    }
                                    Text(theme.rawValue)
                                        .font(.caption.weight(selected ? .semibold : .medium))
                                        .foregroundStyle(Color(nsColor: palette.foreground))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 9)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color(nsColor: palette.background), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .stroke(selected ? preferences.accentColor : Color.primary.opacity(0.14),
                                                lineWidth: selected ? 1.8 : 0.75)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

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
        let palette = MPCodePalette(theme: preferences.editorTheme)
        return VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 0) {
                Text("forall ").foregroundStyle(Color(nsColor: palette.keyword))
                Text("i := ").foregroundStyle(Color(nsColor: palette.foreground))
                Text("1 ").foregroundStyle(Color(nsColor: palette.number))
                Text("to ").foregroundStyle(Color(nsColor: palette.keyword))
                Text("8 ").foregroundStyle(Color(nsColor: palette.number))
                Text("do").foregroundStyle(Color(nsColor: palette.keyword))
            }
            Text("  a[i] := i * i;")
                .foregroundStyle(Color(nsColor: palette.foreground))
            HStack(spacing: 0) {
                Text("  writeln").foregroundStyle(Color(nsColor: palette.builtin))
                Text("(").foregroundStyle(Color(nsColor: palette.foreground))
                Text("'ready'").foregroundStyle(Color(nsColor: palette.string))
                Text(");").foregroundStyle(Color(nsColor: palette.foreground))
            }
        }
        .font(.custom(preferences.editorFontFamily.postScriptName,
                      size: CGFloat(preferences.editorFontSize)))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color(nsColor: palette.background), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color(nsColor: palette.foreground).opacity(0.15)))
        .animation(.easeInOut(duration: 0.15), value: preferences.editorTheme)
    }
}
#endif
