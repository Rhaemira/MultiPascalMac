// Created by Amirali Yazdani on 10/16/26.
#if canImport(SwiftUI)
import AppKit
import Foundation
import MPWinCore
import SwiftUI

struct ParametersView: View {
    @ObservedObject var model: MPWinAppModel
    @Environment(\.dismiss) private var dismiss
    @State private var timing: TimingModel
    @State private var timeLimit = ""
    @State private var policy: SchedulingPolicy
    @State private var seed = ""

    init(model: MPWinAppModel) {
        self.model = model
        _timing = State(initialValue: model.options.timing)
        _timeLimit = State(initialValue: model.options.timeLimit.map(String.init) ?? "")
        _policy = State(initialValue: model.options.policy)
        _seed = State(initialValue: String(model.options.seed))
    }

    private var timeLimitError: String? {
        let value = timeLimit.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        guard let limit = Int(value), limit > 0 else { return "Enter a positive integer, or leave this field blank." }
        return nil
    }

    private var seedError: String? {
        let value = seed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard UInt64(value) != nil else { return "Enter a non-negative whole number." }
        return nil
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Simulation Parameters")
                        .font(.title2.weight(.bold))
                    Text("Tune scheduling and simulated operation costs.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Free Timing") {
                    timing = .free
                }
                .buttonStyle(.bordered)
                .help("Set all simulated instruction and communication costs to zero")
                Button("MPWin Defaults") {
                    timing = TimingModel()
                    timeLimit = ""
                    policy = .roundRobin
                    seed = String(ProgramOptions().seed)
                }
                .buttonStyle(.bordered)
            }
            .padding(20)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ParameterSection(title: "Scheduler", systemImage: "arrow.triangle.2.circlepath", tint: MPTheme.blue) {
                        ParameterPickerRow(title: "Policy", selection: $policy)
                        ParameterTextRow(title: "Time alarm", placeholder: "Optional", text: $timeLimit,
                                         validationMessage: timeLimitError)
                        ParameterTextRow(title: "Random seed", placeholder: "Unsigned integer", text: $seed,
                                         validationMessage: seedError)
                    }

                    ParameterSection(title: "Process", systemImage: "person.2", tint: MPTheme.purple) {
                        ParameterStepperRow(title: "Creation time", value: $timing.processCreation, range: 0...1000)
                        ParameterStepperRow(title: "Context-switch limit", value: $timing.contextSwitchLimit, range: 1...1_000_000)
                        ParameterStepperRow(title: "Context-switch time", value: $timing.contextSwitch, range: 0...1000)
                    }

                    ParameterSection(title: "Communication", systemImage: "arrow.left.arrow.right", tint: MPTheme.mint) {
                        ParameterStepperRow(title: "Channel operation", value: $timing.channelOperation, range: 0...1000)
                        ParameterStepperRow(title: "Link delay", value: $timing.linkDelay, range: 0...1000)
                        ParameterStepperRow(title: "Port setup", value: $timing.portSetup, range: 0...1000)
                    }

                    ParameterSection(title: "Statement costs", systemImage: "function", tint: MPTheme.orange) {
                        ParameterStepperRow(title: "Statement", value: $timing.statement, range: 0...1000)
                        ParameterStepperRow(title: "Conditional", value: $timing.conditional, range: 0...1000)
                        ParameterStepperRow(title: "Write", value: $timing.writeStatement, range: 0...1000)
                        ParameterStepperRow(title: "Read", value: $timing.readStatement, range: 0...1000)
                    }

                    ParameterSection(title: "Profiling", systemImage: "waveform.path", tint: MPTheme.red) {
                        ParameterStepperRow(title: "Profile sample step", value: $timing.profileSampleStep, range: 1...10_000)
                        ParameterStepperRow(title: "Activity sample step", value: $timing.activitySampleStep, range: 1...10_000)
                    }
                }
                .padding(20)
            }

            Divider()

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Apply") {
                    model.applySimulationSettings(timeLimitText: timeLimit, policy: policy, seedText: seed, timing: timing)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(MPTheme.blue)
                .disabled(timeLimitError != nil || seedError != nil)
            }
            .padding(16)
        }
        .frame(minWidth: 520, idealWidth: 620, maxWidth: 760,
               minHeight: 460, idealHeight: 700, maxHeight: 900)
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(MPPreferences.shared.appearance.colorScheme)
    }
}

struct ParameterSection<Content: View>: View {
    let title: String
    let systemImage: String
    let tint: Color
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: systemImage).foregroundStyle(tint)
                Text(title).font(.subheadline.weight(.semibold))
            }
            content
        }
        .padding(14)
        .background(MPTheme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

struct ParameterPickerRow: View {
    let title: String
    @SwiftUI.Binding var selection: SchedulingPolicy
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Picker("", selection: $selection) {
                ForEach(SchedulingPolicy.allCases, id: \.self) { Text($0.displayName).tag($0) }
            }
            .labelsHidden()
            .frame(width: 190)
        }
    }
}

struct ParameterTextRow: View {
    let title: String
    let placeholder: String
    @SwiftUI.Binding var text: String
    var validationMessage: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                Spacer(minLength: 12)
                TextField(placeholder, text: $text)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)
                    .accessibilityLabel(title)
            }
            if let validationMessage {
                Text(validationMessage)
                    .font(.caption2)
                    .foregroundStyle(MPTheme.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

struct ParameterStepperRow: View {
    let title: String
    @SwiftUI.Binding var value: Int
    let range: ClosedRange<Int>
    var body: some View {
        HStack {
            Text(title)
            Spacer()
            Stepper(value: $value, in: range) {
                Text("\(value)")
                    .font(.system(.body, design: .monospaced))
                    .frame(minWidth: 70, alignment: .trailing)
            }
            .controlSize(.small)
        }
    }
}

struct InputView: View {
    @ObservedObject var model: MPWinAppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Program Input")
                        .font(.title2.weight(.bold))
                    Text("Enter values separated by spaces or new lines, or load an input file.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let name = model.inputSourceName {
                    Label(name, systemImage: "doc.text")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(20)

            Divider()

            TextEditor(text: $model.inputText)
                .font(.system(size: 13, design: .monospaced))
                .textEditorStyle(.plain)
                .scrollContentBackground(.hidden)
                .padding(12)
                .background(MPTheme.panel)
                .padding(12)

            HStack(spacing: 8) {
                Button("Load File…") { model.loadInputFile() }
                    .buttonStyle(.bordered)
                Button("Clear") { model.clearInput() }
                    .buttonStyle(.bordered)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Use Input") {
                    model.runWithInput()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(MPTheme.blue)
                .disabled(model.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(16)
        }
        .frame(minWidth: 520, idealWidth: 650, maxWidth: 800,
               minHeight: 400, idealHeight: 520, maxHeight: 800)
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(MPPreferences.shared.appearance.colorScheme)
    }
}

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 14) {
            Group {
                if let iconURL = Bundle.main.url(forResource: "AppIconPreview", withExtension: "png")
                    ?? Bundle.module.url(forResource: "AppIcon", withExtension: "png"),
                   let iconImage = NSImage(contentsOf: iconURL) {
                    Image(nsImage: iconImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(LinearGradient(colors: [MPTheme.blue, MPTheme.purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                        Image(systemName: "cpu.fill")
                            .font(.system(size: 32, weight: .bold))
                            .foregroundStyle(.white)
                    }
                }
            }
            .frame(width: 88, height: 88)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            Text("Multi-Pascal Mac")
                .font(.title.weight(.bold))
            Text("A native macOS implementation of the Multi-Pascal teaching simulator.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Text("Compile Pascal, run FORALL/FORK programs, inspect simulated processors and processes, experiment with timing, and explore processor activity.")
                .font(.caption)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 7) {
                Label("⌘B  Compile · Fn+⌘F9 also available", systemImage: "hammer.fill")
                Label("⌘Return  Run · Fn+F9 on a MacBook", systemImage: "play.fill")
                Label("⌘⇧Return  Step Into · Fn+F7", systemImage: "arrow.right.to.line")
                Label("Esc / ⌘.  Stop the simulation", systemImage: "stop.fill")
                Label("Activity  Inspect simulated processor work", systemImage: "chart.bar.xaxis")
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(MPTheme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text("Created by Amirali Yazdani · Version 1.1.0")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text("Timing is simulated and is not a native CPU benchmark.")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Button("Done") { dismiss() }
                .buttonStyle(.borderedProminent)
                .tint(MPTheme.blue)
                .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .frame(width: 430)
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(MPPreferences.shared.appearance.colorScheme)
    }
}

struct EmptyStateView: View {
    let title: String
    let message: String
    let systemImage: String
    var tint: Color = .secondary
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: systemImage)
                .font(.system(size: 34))
                .foregroundStyle(tint)
            Text(title)
                .font(.headline)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(30)
    }
}

struct MultiPascalCommands: Commands {
    @ObservedObject var model: MPWinAppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New") { model.newFile() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(model.isRunning)
            Button("Open…") { model.openSource() }
                .keyboardShortcut("o", modifiers: .command)
                .disabled(model.isRunning)
            Divider()
            Button("Save") { model.saveSource() }
                .keyboardShortcut("s", modifiers: .command)
            Button("Save As…") { model.saveSourceAs() }
                .keyboardShortcut("s", modifiers: [.command, .shift])
        }

        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { model.showingSettings = true }
                .keyboardShortcut(",", modifiers: .command)
            Button("Simulation Parameters…") { model.showingParameters = true }
                .keyboardShortcut(",", modifiers: [.command, .option])
                .disabled(model.isRunning)
        }

        CommandGroup(after: .toolbar) {
            Divider()
            ForEach(MPWinAppModel.ResultsTab.allCases) { tab in
                Button(tab.rawValue) { model.selectedTab = tab }
            }
            Divider()
            Button("Increase Editor Font Size") {
                MPPreferences.shared.increaseEditorFontSize()
            }
            .keyboardShortcut("+", modifiers: .command)
            Button("Decrease Editor Font Size") {
                MPPreferences.shared.decreaseEditorFontSize()
            }
            .keyboardShortcut("-", modifiers: .command)
            Button("Reset Editor Font Size") {
                MPPreferences.shared.resetEditorFontSize()
            }
            .keyboardShortcut("0", modifiers: .command)
        }

        CommandMenu("Run") {
            Button("Compile") { _ = model.compile() }
                .keyboardShortcut(KeyEquivalent("\u{F70C}"), modifiers: [.command])
                .disabled(model.isRunning)
            Button("Run") { model.run() }
                .keyboardShortcut(KeyEquivalent("\u{F70C}"), modifiers: [])
                .disabled(model.isRunning)
            Button("Continue") { model.continueRun() }
                .disabled(!model.canContinue)
            Button("Step Into") { model.step() }
                .keyboardShortcut(KeyEquivalent("\u{F70A}"), modifiers: [])
                .disabled(model.isRunning)
            Button("Step Over") { model.stepOver() }
                .disabled(model.isRunning || !model.canContinue)
            Divider()
            Button("Stop") { model.stop() }
                .keyboardShortcut(.escape, modifiers: [])
                .disabled(!model.isRunning)
            Button("Reset") { model.reset() }
                .disabled(model.isRunning)
            Divider()
            Menu("Input") {
                Button("Enter / Edit Input…") { model.openInputSheet() }
                    .disabled(model.isRunning)
                Button("Load Input File…") { model.loadInputFile() }
                    .disabled(model.isRunning)
                Button("Clear Input") { model.clearInput() }
                    .disabled(model.isRunning)
            }
            Menu("Breakpoints") {
                Button("Add Breakpoint") { model.addBreakpoint() }
                    .disabled(model.isRunning)
                Button("Clear Breakpoints") { model.clearBreakpoints() }
                    .disabled(model.isRunning)
            }
        }

        CommandMenu("Samples") {
            ForEach(MPWinAppModel.SampleCategory.allCases) { category in
                Menu(category.rawValue) {
                    ForEach(MPWinAppModel.samples.filter { $0.category == category }) { sample in
                        Button(sample.name) { model.openSample(sample) }
                            .disabled(model.isRunning)
                    }
                }
            }
        }

        CommandGroup(replacing: .help) {
            Button("Multi-Pascal Mac Help") { model.showingAbout = true }
        }
    }
}

#endif
