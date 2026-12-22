// Created by Amirali Yazdani on 10/16/26.
#if canImport(SwiftUI)
import AppKit
import Foundation
import MPWinCore
import SwiftUI

enum MPTheme {
    /// Always resolve the app's stored accent, not the macOS-wide control accent.
    /// ContentView observes MPPreferences, so changing this preference redraws
    /// views that read the computed color below.
    static var blue: Color {
        MPAccentColors.color(for: UserDefaults.standard.string(forKey: "multipascal.accent"))
    }
    static let purple = Color(red: 0.55, green: 0.27, blue: 0.95)
    static let mint = Color(red: 0.13, green: 0.72, blue: 0.58)
    static let orange = Color(red: 0.95, green: 0.56, blue: 0.16)
    static let red = Color(red: 0.92, green: 0.23, blue: 0.30)
    static let panel = Color.primary.opacity(0.04)
    static let border = Color.primary.opacity(0.09)
}

extension View {
    @ViewBuilder
    func mpGlassPill(tint: Color? = nil) -> some View {
        if #available(macOS 26.0, *) {
            if let tint {
                self.glassEffect(.regular.tint(tint.opacity(0.14)), in: Capsule())
            } else {
                self.glassEffect(.regular, in: Capsule())
            }
        } else {
            self
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().stroke(Color.primary.opacity(0.10), lineWidth: 0.5))
        }
    }

    @ViewBuilder
    func mpGlassCard(cornerRadius: CGFloat = 12) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        self
            .background(.ultraThinMaterial, in: shape)
            .overlay(
                shape.strokeBorder(
                    LinearGradient(
                        colors: [Color.white.opacity(0.18), Color.primary.opacity(0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
            )
    }
}

struct ContentView: View {
    @ObservedObject var model: MPWinAppModel
    @ObservedObject private var preferences = MPPreferences.shared
    @AppStorage("multipascal.showInspector") private var showInspector = true

    var body: some View {
        VStack(spacing: 0) {
            mainWorkspace
            Divider()
            statusBar
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(preferences.appearance.colorScheme)
        .tint(preferences.accentColor)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { _ = model.compile() } label: {
                    Label("Compile", systemImage: "hammer")
                }
                .keyboardShortcut("b", modifiers: .command)
                .disabled(model.isRunning)
                .help("Compile source (⌘B)")

                Button { model.run() } label: {
                    Label("Run", systemImage: "play.fill")
                }
                .tint(MPTheme.mint)
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(model.isRunning)
                .help("Run the program (⌘Return)")
            }

            ToolbarItem(placement: .principal) {
                VStack(spacing: 2) {
                    HStack(spacing: 6) {
                        Text(model.fileDisplayName)
                            .font(.headline)
                        if model.isDirty {
                            Text("Edited")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Color.primary.opacity(0.08), in: Capsule())
                        }
                    }
                    Text(model.architectureText)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }

            ToolbarItemGroup(placement: .primaryAction) {
                Button { model.step() } label: {
                    Label("Step Into", systemImage: "arrow.right.to.line")
                }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(model.isRunning)
                .help("Execute one source step (⌘⇧Return)")

                Button { model.stepOver() } label: {
                    Label("Step Over", systemImage: "arrow.turn.down.right")
                }
                .disabled(model.isRunning || !model.canContinue)
                .help("Execute current statement without stepping into routines")

                Button { model.continueRun() } label: {
                    Label("Continue", systemImage: "forward.fill")
                }
                .disabled(!model.canContinue)
                .help("Continue from pause")

                Button(role: .destructive) { model.stop() } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!model.isRunning)
                .help("Stop simulation (⌘.)")

                Button { model.reset() } label: {
                    Label("Reset", systemImage: "arrow.counterclockwise")
                }
                .disabled(model.isRunning)
                .help("Reset simulation state")

                statusPill

                Menu {
                    Menu("File") {
                        Button("New Document", systemImage: "doc.badge.plus") { model.newFile() }
                            .disabled(model.isRunning)
                        Button("Open…", systemImage: "folder") { model.openSource() }
                            .disabled(model.isRunning)
                        Divider()
                        Button("Save", systemImage: "square.and.arrow.down") { model.saveSource() }
                        Button("Save As…", systemImage: "square.and.arrow.down.on.square") { model.saveSourceAs() }
                    }
                    Menu("Samples") {
                        ForEach(MPWinAppModel.SampleCategory.allCases) { category in
                            Menu(category.rawValue) {
                                ForEach(MPWinAppModel.samples.filter { $0.category == category }) { sample in
                                    Button(sample.name, systemImage: sample.systemImage) { model.openSample(sample) }
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Input…", systemImage: "keyboard") { model.openInputSheet() }
                        .disabled(model.isRunning)
                    Button("Simulation Parameters…", systemImage: "slider.horizontal.3") { model.showingParameters = true }
                        .disabled(model.isRunning)
                    Button("Settings…", systemImage: "gearshape") { model.showingSettings = true }
                    Button("About Multi-Pascal Mac", systemImage: "info.circle") { model.showingAbout = true }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
                .help("File, samples, parameters and settings")

                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        showInspector.toggle()
                    }
                } label: {
                    Label("Inspector", systemImage: "sidebar.right")
                }
                .keyboardShortcut("i", modifiers: [.command, .option])
                .help("Show or hide the Inspector (⌘⌥I)")
            }
        }
        .sheet(isPresented: $model.showingSettings) {
            SettingsView(preferences: preferences)
        }
        .sheet(isPresented: $model.showingParameters) {
            ParametersView(model: model)
        }
        .sheet(isPresented: $model.showingInput) {
            InputView(model: model)
        }
        .sheet(isPresented: $model.showingAbout) {
            AboutView()
        }
    }

    private var currentStatusTint: Color {
        if model.isRunning { return MPTheme.orange }
        if !model.diagnostics.isEmpty || model.lastOutcome?.isFailure == true { return MPTheme.red }
        return MPTheme.mint
    }

    private var statusPill: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(currentStatusTint)
                .frame(width: 7, height: 7)
                .shadow(color: currentStatusTint.opacity(0.45), radius: 3)
            Text(model.statusMessage)
                .lineLimit(1)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .mpGlassPill(tint: currentStatusTint)
    }

    private var mainWorkspace: some View {
        VSplitView {
            HSplitView {
                sourcePane
                    .frame(minWidth: 450, idealWidth: 820)
                if showInspector {
                    inspectorPane
                        .frame(minWidth: 245, idealWidth: 310, maxWidth: 360)
                }
            }
            .frame(minHeight: 350)

            resultsPane
                .frame(minHeight: 180)
        }
    }

    private var sourcePane: some View {
        PascalCodeEditor(
            text: SwiftUI.Binding(
                get: { model.source },
                set: { model.source = $0 }
            ),
            breakpoints: model.isSourceOutOfDate ? [] : model.breakpoints,
            activeLines: model.activeSourceLines,
            focusLine: model.focusSourceLine,
            diagnosticLine: model.diagnosticLine,
            revealRequest: model.revealRequest,
            editorTheme: preferences.editorTheme,
            editorFontFamily: preferences.editorFontFamily,
            editorFontSize: preferences.editorFontSize,
            onToggleBreakpoint: { model.toggleBreakpoint(line: $0) }
        )
        .background(.background)
    }

    private var inspectorPane: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                inspectorCard(title: "Debugger", icon: "ladybug.fill", tint: MPTheme.purple) {
                    if let summary = model.pauseSummary {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "pause.circle.fill").foregroundStyle(MPTheme.orange)
                            Text(summary).font(.system(.caption, design: .monospaced).weight(.semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            Button { model.revealCurrentExecution() } label: {
                                Image(systemName: "scope")
                            }
                            .buttonStyle(.borderless)
                            .help("Jump to the current execution line")
                        }
                    } else {
                        Text("Run or step the program to inspect a paused process.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !model.processes.isEmpty {
                        Picker("Process", selection: $model.selectedProcessID) {
                            ForEach(model.processes) { process in
                                Text("P\(process.id) · \(process.routineName)")
                                    .tag(Optional(process.id))
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .disabled(model.isRunning)
                    }
                    HStack {
                        Text("Variables").font(.caption.weight(.semibold))
                        Spacer()
                        Text("\(model.debuggerVariables.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if model.debuggerVariables.isEmpty {
                        Text("No stack variables available.").font(.caption2).foregroundStyle(.secondary)
                    } else {
                        ForEach(model.debuggerVariables) { variable in
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text(variable.name).font(.system(.caption, design: .monospaced).weight(.medium))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text(variable.value).font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.primary).lineLimit(1)
                            }
                            Text("\(variable.scope) · \(variable.type)")
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                    if !model.debugChannelStates.isEmpty {
                        Divider()
                        HStack {
                            Text("Channels").font(.caption.weight(.semibold))
                            Spacer()
                            Text("\(model.debugChannelStates.count)")
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        ForEach(model.debugChannelStates) { channel in
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text(channel.name)
                                    .font(.system(.caption, design: .monospaced).weight(.medium))
                                    .lineLimit(1)
                                Spacer(minLength: 4)
                                Text("\(channel.queuedValues)/\(channel.capacity)")
                                    .font(.system(.caption, design: .monospaced))
                                Text(channel.receiverProcessID.map { "P\($0)" } ?? "Unassigned")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.08))
                                    if channel.queuedValues > 0 {
                                        Capsule()
                                            .fill(channel.queuedValues >= channel.capacity ? MPTheme.orange : MPTheme.blue)
                                            .frame(width: proxy.size.width * min(1, CGFloat(channel.queuedValues) / CGFloat(max(1, channel.capacity))))
                                    }
                                }
                            }
                            .frame(height: 4)
                            Text("\(channel.scope) · queued / capacity · receiver")
                                .font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                    Divider()
                    HStack(spacing: 6) {
                        TextField("Watch expression", text: $model.watchInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit(model.addWatchExpression)
                        Button { model.addWatchExpression() } label: { Image(systemName: "plus") }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.watchInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    ForEach(model.watchResults) { watch in
                        HStack(alignment: .top, spacing: 5) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(watch.expression).font(.system(.caption, design: .monospaced)).lineLimit(2)
                                Text(watch.error ?? watch.value)
                                    .font(.system(.caption2, design: .monospaced))
                                    .foregroundStyle(watch.error == nil ? .secondary : MPTheme.red)
                                    .lineLimit(3)
                            }
                            Spacer(minLength: 0)
                            Button { model.removeWatchExpression(watch.expression) } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                    if !model.watchResults.isEmpty {
                        Text("Watches are read-only. Routine calls and channel reads are disabled.")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                }
                Divider()
                inspectorCard(title: "Breakpoints", icon: "circle.fill", tint: MPTheme.orange) {
                    HStack(spacing: 7) {
                        TextField("Line", text: $model.breakpointText)
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("Breakpoint source line")
                            .help("Enter an executable source line number")
                            .onSubmit(model.addBreakpoint)
                            .disabled(model.isRunning)
                        Button {
                            model.addBreakpoint()
                        } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(MPTheme.orange)
                        .help("Add a breakpoint to an executable source line")
                        .disabled(model.isRunning)
                    }

                    if model.breakpoints.isEmpty {
                        Text("No breakpoints. Click the gutter or enter a line number.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(spacing: 6) {
                            ForEach(model.breakpoints.sorted(), id: \.self) { line in
                                HStack {
                                    Button {
                                        model.reveal(line: line)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Circle().fill(MPTheme.orange).frame(width: 7, height: 7)
                                            Text("Line \(line)")
                                                .font(.system(.caption, design: .monospaced))
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .help("Jump to line \(line)")
                                    Spacer()
                                    Text("\(model.breakpointHitCounts[line, default: 0]) hits")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Button {
                                        model.removeBreakpoint(line)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.borderless)
                                    .help("Remove breakpoint at line \(line)")
                                    .disabled(model.isRunning)
                                }
                            }
                        }
                        Button("Clear all") { model.clearBreakpoints() }
                            .font(.caption.weight(.medium))
                            .buttonStyle(.borderless)
                            .disabled(model.isRunning)
                    }
                }
                Divider()
                inspectorCard(title: "Input", icon: "keyboard", tint: MPTheme.blue) {
                    HStack(spacing: 10) {
                        Image(systemName: model.inputSourceName == nil ? "circle.dashed" : "checkmark.circle.fill")
                            .foregroundStyle(model.inputSourceName == nil ? .secondary : MPTheme.mint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(model.inputSourceName ?? "No input loaded")
                                .font(.subheadline.weight(.medium))
                            if !model.hasCompiledProgram {
                                Text("Compile to inspect input requirements.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(model.compiledProgram?.requiresInput == true
                                     ? "This program reads input."
                                     : "Input is optional for the current program.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                    }
                    HStack(spacing: 8) {
                        Button("Enter / Edit") { model.openInputSheet() }
                            .buttonStyle(.bordered)
                            .disabled(model.isRunning)
                        Button("Load File…") { model.loadInputFile() }
                            .buttonStyle(.bordered)
                            .disabled(model.isRunning)
                    }
                }
            }
        }
        .background(.ultraThinMaterial)
    }

    private func inspectorCard<Content: View>(title: String, icon: String, tint: Color,
                                              @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                Spacer()
            }
            content()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var resultsPane: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("Results", selection: $model.selectedTab) {
                    ForEach(MPWinAppModel.ResultsTab.allCases) { tab in
                        HStack(spacing: 5) {
                            Label(tab.rawValue, systemImage: tab.systemImage)
                            if tab == .diagnostics && !model.diagnostics.isEmpty {
                                Circle().fill(MPTheme.red).frame(width: 6, height: 6)
                            }
                        }
                        .tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 500)
                Spacer(minLength: 4)
                if !model.output.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.output, forType: .string)
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("Copy program output to clipboard")

                    Button {
                        model.saveLogFile()
                    } label: {
                        Label("Save Log", systemImage: "square.and.arrow.down")
                    }
                    .buttonStyle(.borderless)
                    .help("Save the current program output")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(.bar)

            Divider()

            ZStack {
                switch model.selectedTab {
                case .output:
                    OutputView(text: model.output,
                               awaitingInput: model.awaitingInput,
                               typedInput: model.typedInputLines,
                               pauseSummary: model.pauseSummary,
                               onJumpToCurrent: { model.revealCurrentExecution() },
                               onCompile: { _ = model.compile() },
                               onRun: { model.run() },
                               onSubmit: { model.submitConsoleLine($0) })
                case .processes:
                    ProcessTableView(processes: model.processes,
                                     selectedProcessID: $model.selectedProcessID,
                                     isRunning: model.isRunning)
                case .metrics:
                    MetricsView(model: model)
                case .activity:
                    ActivityView(model: model)
                case .diagnostics:
                    DiagnosticsView(text: model.diagnostics,
                                    line: model.diagnosticLine,
                                    title: diagnosticsTitle,
                                    onReveal: { model.reveal(line: $0) })
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(.background)
    }

    private var diagnosticsTitle: String {
        if model.statusMessage == "Compilation failed" { return "Compiler error" }
        if model.statusMessage.hasPrefix("Breakpoint rejected") { return "Breakpoint error" }
        if model.lastOutcome?.isFailure == true || model.statusMessage == "Runtime error" {
            return "Run error"
        }
        return "Diagnostic"
    }

    private var statusBar: some View {
        HStack(spacing: 10) {
            HStack(spacing: 7) {
                Circle()
                    .fill(currentStatusTint)
                    .frame(width: 7, height: 7)
                Text(model.statusMessage)
                    .lineLimit(1)
            }
            .font(.caption.weight(.medium))

            Spacer()

            if let inputSourceName = model.inputSourceName {
                Label(inputSourceName, systemImage: "keyboard")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            Text("MPWin dialect · ⌘⇧Return Step Into · Esc / ⌘. Stop")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
    }
}


#endif
