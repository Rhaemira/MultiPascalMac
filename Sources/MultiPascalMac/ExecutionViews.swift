// Created by Amirali Yazdani on 10/16/26.
#if canImport(SwiftUI)
import AppKit
import Foundation
import MPWinCore
import SwiftUI

struct InspectorRow: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .lineLimit(2)
                .truncationMode(.tail)
        }
    }
}

struct OutputView: View {
    let text: String
    var awaitingInput: Bool = false
    var typedInput: [String] = []
    var pauseSummary: String? = nil
    var onJumpToCurrent: () -> Void = {}
    let onCompile: () -> Void
    let onRun: () -> Void
    var onSubmit: (String) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            if let pauseSummary {
                HStack(spacing: 9) {
                    Image(systemName: "pause.circle.fill").foregroundStyle(MPTheme.orange)
                    Text(pauseSummary).font(.system(.caption, design: .monospaced).weight(.semibold))
                    Spacer()
                    Button("Jump to line", systemImage: "scope", action: onJumpToCurrent)
                        .buttonStyle(.bordered).controlSize(.small)
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(MPTheme.orange.opacity(0.09))
                Divider()
            }
            content
            if awaitingInput {
                Divider()
                ConsoleInputBar(typedInput: typedInput, onSubmit: onSubmit)
            }
        }
    }

    private var content: some View {
        Group {
            if text.isEmpty {
                VStack(spacing: 12) {
                    Spacer(minLength: 20)
                    Image(systemName: "terminal")
                        .font(.system(size: 36, weight: .medium))
                        .foregroundStyle(MPTheme.blue)
                        .frame(width: 70, height: 70)
                        .background(MPTheme.blue.opacity(0.09), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    Text("Your program output appears here")
                        .font(.headline)
                    Text("Compile to check your source, then run to see WRITE and WRITELN results.\nNumeric READ / READLN requests can be answered in the console below the output. Step asks for input before execution.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 450)
                    HStack(spacing: 10) {
                        Button(action: onCompile) {
                            Label("Compile", systemImage: "hammer.fill")
                        }
                        .buttonStyle(.bordered)
                        .tint(MPTheme.blue)
                        Button(action: onRun) {
                            Label("Run program", systemImage: "play.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(MPTheme.mint)
                    }
                    .padding(.top, 3)
                    Spacer(minLength: 24)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(24)
            } else {
                ScrollView {
                    Text(text)
                        .font(.system(size: 13, weight: .regular, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
            }
        }
    }
}

/// The console line shown under the output while a program waits at a READ.
struct ConsoleInputBar: View {
    let typedInput: [String]
    let onSubmit: (String) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "keyboard")
                    .foregroundStyle(MPTheme.purple)
                Text("Waiting for numeric READ / READLN input")
                    .font(.caption.weight(.semibold))
                Spacer()
                if !typedInput.isEmpty {
                    Text("Typed so far: " + typedInput.joined(separator: " ⏎ "))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            HStack(spacing: 8) {
                Text(">")
                    .font(.system(size: 13, weight: .bold, design: .monospaced))
                    .foregroundStyle(MPTheme.purple)
                TextField("Type a value and press Return", text: $draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, design: .monospaced))
                    .focused($focused)
                    .onSubmit(send)
                Button("Send", action: send)
                    .buttonStyle(.borderedProminent)
                    .tint(MPTheme.purple)
                    .controlSize(.small)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(MPTheme.panel, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text("The deterministic simulation replays from the start with this input added. Character reads are not interactive yet.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(MPTheme.purple.opacity(0.06))
        .onAppear { focused = true }
    }

    private func send() {
        let line = draft
        draft = ""
        onSubmit(line)
        focused = true
    }
}

struct DiagnosticsView: View {
    let text: String
    var line: Int? = nil
    var title: String = "Diagnostic"
    var onReveal: (Int) -> Void = { _ in }
    var body: some View {
        Group {
            if text.isEmpty {
                EmptyStateView(title: "All clear", message: "Compiler and runtime diagnostics will appear here.", systemImage: "checkmark.circle.fill", tint: MPTheme.mint)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(title, systemImage: "exclamationmark.triangle.fill")
                                .font(.headline)
                                .foregroundStyle(MPTheme.red)
                            Spacer()
                            if let line {
                                Button {
                                    onReveal(line)
                                } label: {
                                    Label("Show line \(line)", systemImage: "arrow.right.circle")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        Text(text)
                            .font(.system(size: 13, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(13)
                            .background(MPTheme.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .padding(16)
                }
            }
        }
    }
}

struct ProcessTableView: View {
    let processes: [ProcessStatus]
    @SwiftUI.Binding var selectedProcessID: Int?
    var isRunning = false
    var body: some View {
        if processes.isEmpty {
            EmptyStateView(title: "No processes", message: "Run or step a program to inspect the simulated process tree.", systemImage: "person.3.sequence")
        } else {
            Table(processes, selection: $selectedProcessID) {
                TableColumn("ID") { Text("P\($0.id)").font(.system(.caption, design: .monospaced)) }
                    .width(min: 55, ideal: 65)
                TableColumn("Procedure") { Text($0.routineName).font(.system(.caption, design: .monospaced)) }
                TableColumn("Line") { Text("\($0.lineNumber)").monospacedDigit() }
                    .width(min: 50, ideal: 55)
                TableColumn("State") { StateBadge(state: $0.state) }
                TableColumn("Processor") { Text("P\($0.processor)").monospacedDigit() }
                    .width(min: 70, ideal: 80)
                TableColumn("Waiting") {
                    Text($0.blockReason?.description ?? "—")
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .disabled(isRunning)
        }
    }
}

struct StateBadge: View {
    let state: ProcessState
    var tint: Color {
        switch state {
        case .ready: return MPTheme.blue
        case .running: return MPTheme.mint
        case .preempted: return MPTheme.orange
        case .blocked: return MPTheme.purple
        case .delayed: return .teal
        case .terminated: return .secondary
        }
    }
    var body: some View {
        Text(state.statusText)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(tint.opacity(0.11), in: Capsule())
    }
}

struct MetricsView: View {
    @ObservedObject var model: MPWinAppModel

    private var speedup: Double? {
        guard model.metrics.parallelTime > 0, model.metrics.sequentialTime > 0 else { return nil }
        return Double(model.metrics.sequentialTime) / Double(model.metrics.parallelTime)
    }

    private var efficiencyPercent: Double? {
        guard let speedup else { return nil }
        return (speedup / Double(max(1, model.usedProcessorCount))) * 100
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 12)], spacing: 12) {
                    MetricCard(title: "Speedup", value: speedup.map { String(format: "%.2f×", $0) } ?? "—", caption: "Sequential ÷ parallel", icon: "gauge.with.dots.needle.50percent", tint: MPTheme.blue)
                    MetricCard(title: "Efficiency", value: efficiencyPercent.map { String(format: "%.0f%%", $0) } ?? "—", caption: "Speedup ÷ processors used", icon: "bolt.circle", tint: MPTheme.blue)
                    MetricCard(title: "Simulated parallel time", value: "\(model.metrics.parallelTime)", caption: "Busiest virtual processor", icon: "clock", tint: MPTheme.blue)
                    MetricCard(title: "Sequential time", value: "\(model.metrics.sequentialTime)", caption: "Estimated serial work", icon: "arrow.left.arrow.right", tint: MPTheme.blue)
                    MetricCard(title: "Processors", value: "\(model.usedProcessorCount)", caption: "Actually used", icon: "cpu", tint: MPTheme.blue)
                }

                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Performance summary")
                            .font(.headline)
                        Text("Deterministic simulator · virtual processor timing, not native CPU benchmarking")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(model.metrics.report(processorsUsed: model.usedProcessorCount))
                            .font(.system(size: 12, design: .monospaced))
                            .textSelection(.enabled)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(MPTheme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Run state")
                            .font(.headline)
                        Label(model.lastOutcome == .completed ? "Completed" : (model.lastOutcome == nil ? "Not run" : "See diagnostics"),
                              systemImage: model.lastOutcome == .completed ? "checkmark.circle.fill" : "circle.dashed")
                            .foregroundStyle(model.lastOutcome == .completed ? MPTheme.mint : .secondary)
                        Text("Statements: \(model.metrics.executedStatements)")
                        Text("Context switches: \(model.metrics.switches)")
                    }
                    .font(.caption)
                    .frame(width: 190, alignment: .leading)
                    .padding(14)
                    .background(MPTheme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .padding(16)
        }
    }
}

struct MetricCard: View {
    let title: String
    let value: String
    let caption: String
    let icon: String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit()
            Text(caption)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .mpGlassCard(cornerRadius: 14)
    }
}

struct ActivityView: View {
    @ObservedObject var model: MPWinAppModel
    /// Debugger selection must not silently filter the complete processor graph.
    /// The user can opt into a one-process trace explicitly with this control.
    @State private var selectedProcessOnly = false

    private var isFilteringSelectedProcess: Bool {
        selectedProcessOnly && model.selectedProcessID != nil
    }

    private var events: [ProcessorActivityEvent] {
        guard isFilteringSelectedProcess, let selected = model.selectedProcessID else {
            return model.processorActivity
        }
        return model.processorActivity.filter { $0.processID == selected }
    }

    /// Use the architecture as the source of truth. A processor remains visible
    /// even when it received no work and therefore has no trace events.
    private var processorCount: Int {
        max(model.configuredProcessorCount,
            max(model.processorLoad.count, model.processorBusyTime.count))
    }

    private var visibleProcessorLoad: [Int] {
        if isFilteringSelectedProcess {
            var counts = [Int](repeating: 0, count: processorCount)
            for event in events where event.kind == .instruction
                && event.processor >= 0 && event.processor < processorCount {
                counts[event.processor] += 1
            }
            return counts
        }
        return (0..<processorCount).map { index in
            index < model.processorLoad.count ? model.processorLoad[index] : 0
        }
    }

    /// Machine.processorBusyTime is the authoritative total for each processor.
    /// In the optional one-process view, sum only that process's recorded event costs.
    private var processorWork: [Int] {
        if isFilteringSelectedProcess {
            var totals = [Int](repeating: 0, count: processorCount)
            for event in events where event.kind != .delay
                && event.processor >= 0 && event.processor < processorCount {
                totals[event.processor] += event.duration
            }
            return totals
        }
        return (0..<processorCount).map { index in
            index < model.processorBusyTime.count ? model.processorBusyTime[index] : 0
        }
    }

    /// A user can set every simulator cost to zero. In that mode the busy-time
    /// counters are correctly zero, so show the exact statement counts instead
    /// of rendering every processor as idle.
    private var usesInstructionCountFallback: Bool {
        processorWork.allSatisfy { $0 == 0 } && visibleProcessorLoad.contains { $0 > 0 }
    }

    private var workloadValues: [Int] {
        usesInstructionCountFallback ? visibleProcessorLoad : processorWork
    }

    private var timelineEnd: Int {
        max(1, max(events.map(\.endTime).max() ?? 0, processorWork.max() ?? 0))
    }

    private var activeProcessorCount: Int {
        if isFilteringSelectedProcess {
            return Set(events.filter { $0.kind == .instruction }.map(\.processor)).count
        }
        return (0..<processorCount).filter { index in
            (index < model.processorLoad.count && model.processorLoad[index] > 0)
                || (index < model.processorBusyTime.count && model.processorBusyTime[index] > 0)
        }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if model.processorLoad.isEmpty && model.processorActivity.isEmpty {
                    EmptyStateView(title: "No activity", message: "Processor activity appears after a run.", systemImage: "chart.bar.xaxis")
                } else {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Processor activity")
                                .font(.headline)
                            Text("All configured processors · P0–P\(max(processorCount - 1, 0)); idle processors remain visible")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let selected = model.selectedProcessID {
                            Toggle(isOn: $selectedProcessOnly) {
                                Text("Process \(selected) only")
                                    .font(.caption)
                            }
                            .toggleStyle(.switch)
                            .disabled(model.isRunning)
                            .help("Filter the graphs and trace to the selected process")
                        } else {
                            Text("Select a process to enable process filtering")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }

                    HStack(spacing: 10) {
                        ActivityMetric(title: "Processors with work", value: "\(activeProcessorCount)", detail: "of \(processorCount) configured")
                        ActivityMetric(title: "Instruction events", value: "\(events.filter { $0.kind == .instruction }.count)", detail: "recorded in trace")
                        ActivityMetric(title: "Processor cost", value: "\(processorWork.reduce(0, +))", detail: "sum of busy cost units")
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Processor workload")
                                .font(.headline)
                            Text(usesInstructionCountFallback
                                 ? "Timing costs are set to zero, so bars show actual instruction counts instead of cost."
                                 : (isFilteringSelectedProcess
                                    ? "Recorded compute and scheduler cost for the selected process; sleep and delivery intervals are excluded."
                                    : "Actual accumulated processor busy-cost counters. Percentages are relative to the busiest processor, not CPU utilization."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        let work = workloadValues
                        let displayedLoad = visibleProcessorLoad
                        let maximum = max(work.max() ?? 0, 1)
                        VStack(spacing: 9) {
                            ForEach(0..<processorCount, id: \.self) { index in
                                let load = index < displayedLoad.count ? displayedLoad[index] : 0
                                let cost = index < work.count ? work[index] : 0
                                let relative = Int((Double(cost) / Double(maximum) * 100).rounded())
                                HStack(spacing: 10) {
                                    Text("P\(index)")
                                        .font(.system(.caption, design: .monospaced).weight(.semibold))
                                        .frame(width: 34, alignment: .leading)
                                    GeometryReader { proxy in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(MPTheme.panel)
                                            if cost > 0 {
                                                Capsule()
                                                    .fill(MPTheme.blue.gradient)
                                                    .frame(width: proxy.size.width * CGFloat(cost) / CGFloat(maximum))
                                            }
                                        }
                                    }
                                    .frame(height: 10)
                                    VStack(alignment: .trailing, spacing: 1) {
                                        Text(cost == 0 && load == 0 ? "Idle" : "\(relative)% of max")
                                            .font(.system(.caption, design: .monospaced).weight(.semibold))
                                        Text(usesInstructionCountFallback ? "\(load) instructions" : "\(cost) cost · \(load) ops")
                                            .font(.system(size: 9, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(width: 125, alignment: .trailing)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(MPTheme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Processor timeline")
                                    .font(.headline)
                                Text("Every configured processor is shown, including idle processors.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 10) {
                                ActivityLegend(color: MPTheme.blue, title: "Instruction")
                                ActivityLegend(color: MPTheme.orange, title: "Context switch")
                                ActivityLegend(color: .teal, title: "Sleep / delivery")
                            }
                        }

                        if events.isEmpty {
                            Text("No trace events were recorded for this run.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 18)
                        } else {
                            ProcessorTimelineCanvas(events: events, processorCount: processorCount, maxTime: timelineEnd)
                                .frame(height: CGFloat(processorCount) * 36 + 42)
                        }

                        Text("Each lane uses its own processor-local virtual clock, including delayed intervals. Positions across processors are not a globally synchronized wall-clock timeline and are not host CPU measurements.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                    .background(MPTheme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                    if model.activityTraceTruncated {
                        Label("The timeline reached its 50,000-event safety cap. The shown trace covers the beginning of execution.", systemImage: "info.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(10)
                        if isFilteringSelectedProcess {
                            Text("Selected-process instruction counts and workload are derived from this bounded trace and may be partial.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                        }
                    }

                    if !events.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Recent activity events")
                                .font(.headline)
                            ForEach(Array(events.suffix(60).reversed()), id: \.id) { event in
                                Button {
                                    model.selectProcess(event.processID)
                                    if event.line > 0 { model.reveal(line: event.line) }
                                } label: {
                                    HStack(spacing: 8) {
                                        RoundedRectangle(cornerRadius: 2)
                                            .fill(activityColor(for: event.kind))
                                            .frame(width: 4, height: 28)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("P\(event.processor) · Process \(event.processID) · \(event.label)")
                                                .font(.system(.caption, design: .monospaced).weight(.medium))
                                            Text(activityDetail(for: event))
                                                .font(.caption2)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text("\(event.startTime) → \(event.endTime)")
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .disabled(model.isRunning)
                                .padding(.vertical, 2)
                            }
                        }
                        .padding(14)
                        .background(MPTheme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    if !model.profile.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Profile samples")
                                .font(.headline)
                            ForEach(Array(model.profile.suffix(100).enumerated()), id: \.offset) { _, sample in
                                HStack {
                                    Text("t=\(sample.time)")
                                    Text("process \(sample.processID)")
                                    Text("P\(sample.processor)")
                                    Text("line \(sample.line)")
                                }
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                            }
                        }
                        .padding(14)
                        .background(MPTheme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(16)
        }
    }

    private func activityColor(for kind: ProcessorActivityKind) -> Color {
        switch kind {
        case .instruction: return MPTheme.blue
        case .contextSwitch: return MPTheme.orange
        case .delay: return .teal
        }
    }

    private func activityDetail(for event: ProcessorActivityEvent) -> String {
        switch event.kind {
        case .instruction:
            return event.line > 0 ? "Source line \(event.line) · select to inspect" : "Instruction event"
        case .contextSwitch:
            return "Scheduler overhead"
        case .delay:
            return "Delayed interval · no processor work is charged during this wait"
        }
    }
}

private struct ActivityMetric: View {
    let title: String
    let value: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value)
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .mpGlassCard(cornerRadius: 11)
    }
}

private struct ActivityLegend: View {
    let color: Color
    let title: String

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 9, height: 9)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct ProcessorTimelineCanvas: View {
    let events: [ProcessorActivityEvent]
    let processorCount: Int
    let maxTime: Int

    private var eventsByProcessor: [Int: [ProcessorActivityEvent]] {
        Dictionary(grouping: events, by: \.processor)
    }

    var body: some View {
        GeometryReader { geometry in
            Canvas { context, size in
                let labelWidth: CGFloat = 42
                let topPadding: CGFloat = 24
                let laneHeight: CGFloat = 36
                let plotWidth = max(1, size.width - labelWidth - 8)
                let effectiveMax = CGFloat(max(maxTime, 1))
                let scale = plotWidth / effectiveMax
                let laneBottom = topPadding + CGFloat(max(processorCount, 1)) * laneHeight

                for tick in 0...4 {
                    let value = Int((Double(maxTime) * Double(tick) / 4.0).rounded())
                    let x = labelWidth + CGFloat(value) * scale
                    var grid = Path()
                    grid.move(to: CGPoint(x: x, y: topPadding - 3))
                    grid.addLine(to: CGPoint(x: x, y: laneBottom))
                    context.stroke(grid, with: .color(Color.secondary.opacity(0.18)), lineWidth: 1)
                    context.draw(
                        Text("\(value)").font(.system(size: 9, design: .monospaced)).foregroundColor(.secondary),
                        at: CGPoint(x: x, y: 10), anchor: .center)
                }

                for processor in 0..<max(processorCount, 1) {
                    let laneY = topPadding + CGFloat(processor) * laneHeight
                    context.draw(
                        Text("P\(processor)").font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundColor(.secondary),
                        at: CGPoint(x: 19, y: laneY + 13), anchor: .center)
                    let laneRect = CGRect(x: labelWidth, y: laneY + 3, width: plotWidth, height: 22)
                    context.fill(Path(roundedRect: laneRect, cornerRadius: 4), with: .color(Color.secondary.opacity(0.06)))

                    for event in eventsByProcessor[processor] ?? [] {
                        let x = labelWidth + CGFloat(max(0, event.startTime)) * scale
                        let eventWidth: CGFloat = event.duration == 0 ? 2 : max(2, CGFloat(event.duration) * scale)
                        let availableWidth = max(0, labelWidth + plotWidth - x)
                        guard availableWidth > 0 else { continue }
                        let rect = CGRect(x: x, y: laneY + 5, width: min(eventWidth, availableWidth), height: 18)
                        let color = timelineColor(for: event)
                        context.fill(Path(roundedRect: rect, cornerRadius: 3), with: .color(color.opacity(0.88)))
                        if rect.width > 52 && event.kind == .instruction {
                            context.draw(
                                Text(event.line > 0 ? "proc\(event.processID) L\(event.line) \(event.label)" : event.label)
                                    .font(.system(size: 8, weight: .medium, design: .monospaced))
                                    .foregroundColor(.white),
                                at: CGPoint(x: rect.midX, y: rect.midY), anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private func timelineColor(for event: ProcessorActivityEvent) -> Color {
        switch event.kind {
        case .instruction: return MPTheme.blue
        case .contextSwitch: return MPTheme.orange
        case .delay: return .teal
        }
    }
}


#endif
