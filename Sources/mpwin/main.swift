// Created by Amirali Yazdani on 10/16/26.
import Foundation
import MPWinCore

@inline(__always)
func writeError(_ message: String) {
    FileHandle.standardError.write(Data(message.utf8))
}

func decodeText(_ data: Data) -> String? {
    if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
    if let windows1252 = String(data: data, encoding: .windowsCP1252) { return windows1252 }
    return String(data: data, encoding: .isoLatin1)
}

func diagnosticObject(_ error: Error) -> [String: Any] {
    if let mpwin = error as? MPWinError {
        return [
            "kind": String(describing: mpwin.kind),
            "message": mpwin.message,
            "line": mpwin.location.line,
            "column": mpwin.location.column,
            "description": mpwin.description
        ]
    }
    return ["kind": "error", "message": String(describing: error)]
}

extension MPWinError {
    fileprivate var kind: String {
        switch self {
        case .syntax: return "syntax"
        case .semantic: return "semantic"
        case .runtime: return "runtime"
        }
    }
}

struct CLI {
    let arguments: [String]

    private struct Settings {
        var sourcePath: String
        var inputPath: String?
        var options = ProgramOptions()
        var freeTiming = false
        var checkOnly = false
        var json = false
        var trace = false
        var stats = false
    }

    func run() -> Int32 {
        if arguments.contains("--help") || arguments.contains("-h") || arguments.count == 1 {
            printHelp()
            return 0
        }

        do {
            var settings = try parseArguments()
            if settings.freeTiming { settings.options.timing = .free }
            let sourceData = try Data(contentsOf: URL(fileURLWithPath: settings.sourcePath))
            guard let source = decodeText(sourceData) else {
                throw CLIError("The source file is neither UTF-8, Windows-1252 nor Latin-1 text.")
            }

            var parser = try Parser(source: source)
            let unit = try parser.parseProgram()
            let program = try Loader.load(unit)

            if settings.checkOnly {
                if settings.json {
                    emitJSON([
                        "status": "success",
                        "outcome": "compiled",
                        "output": "",
                        "metrics": NSNull(),
                        "diagnostics": [String](),
                        "trace": [Any]()
                    ])
                } else {
                    print("Compilation successful: \(settings.sourcePath)")
                }
                return 0
            }

            if let inputPath = settings.inputPath {
                let inputData: Data
                if inputPath == "-" {
                    inputData = FileHandle.standardInput.readDataToEndOfFile()
                } else {
                    inputData = try Data(contentsOf: URL(fileURLWithPath: inputPath))
                }
                guard let input = decodeText(inputData) else {
                    throw CLIError("The input file is neither UTF-8, Windows-1252 nor Latin-1 text.")
                }
                settings.options.input = input
            }

            let machine = Machine(program: program, options: settings.options)
            machine.start()
            let outcome = machine.run()
            let outcomeName = outcomeName(for: outcome)
            let diagnostics = diagnosticStrings(for: outcome)
            let exitCode = exitCode(for: outcome)

            if settings.json {
                let metrics: [String: Any] = [
                    "virtualTime": machine.metrics.time,
                    "executedStatements": machine.metrics.executedStatements,
                    "contextSwitches": machine.metrics.switches,
                    "processCount": machine.metrics.processCount,
                    "sequentialTime": machine.metrics.sequentialTime,
                    "parallelTime": machine.metrics.parallelTime,
                    "deadlocked": machine.metrics.deadlocked
                ]
                let trace: [[String: Any]] = settings.trace ? machine.processorActivity.map { event in
                    [
                        "processor": event.processor,
                        "processID": event.processID,
                        "line": event.line,
                        "label": event.label,
                        "kind": event.kind.rawValue,
                        "startTime": event.startTime,
                        "endTime": event.endTime
                    ]
                } : []
                emitJSON([
                    "status": exitCode == 0 ? "success" : "failure",
                    "outcome": outcomeName,
                    "output": machine.output,
                    "metrics": metrics,
                    "diagnostics": diagnostics,
                    "trace": trace
                ])
            } else {
                FileHandle.standardOutput.write(Data(machine.output.utf8))
                if settings.stats {
                    writeError("\n--- Performance Statistics ---\n")
                    writeError(machine.metrics.report(
                        processorsUsed: Set(machine.status.map(\.processor)).count))
                }
                if settings.trace {
                    for event in machine.processorActivity {
                        writeError(String(format: "P%d  #%d  L%d  %@  %@  %d→%d\n",
                                           event.processor, event.processID, event.line,
                                           event.kind.rawValue, event.label,
                                           event.startTime, event.endTime))
                    }
                }
                for diagnostic in diagnostics { writeError("\(diagnostic)\n") }
            }
            return exitCode
        } catch {
            if arguments.contains("--json") {
                emitJSON([
                    "status": "failure",
                    "outcome": "error",
                    "output": "",
                    "metrics": NSNull(),
                    "diagnostics": [diagnosticObject(error)],
                    "trace": [Any]()
                ])
            } else {
                writeError("Error: \(error)\n")
            }
            return 1
        }
    }

    private func parseArguments() throws -> Settings {
        guard arguments.count >= 2 else { throw CLIError("A source file is required.") }
        var settings = Settings(sourcePath: arguments[1])
        var index = 2
        while index < arguments.count {
            switch arguments[index] {
            case "--input":
                guard index + 1 < arguments.count else { throw CLIError("Missing value for --input.") }
                settings.inputPath = arguments[index + 1]
                index += 2
            case "--time-limit":
                guard index + 1 < arguments.count,
                      let value = Int(arguments[index + 1]), value > 0 else {
                    throw CLIError("--time-limit expects a positive integer.")
                }
                settings.options.timeLimit = value
                index += 2
            case "--free":
                settings.freeTiming = true
                index += 1
            case "--policy":
                guard index + 1 < arguments.count,
                      let policy = parsePolicy(arguments[index + 1]) else {
                    throw CLIError("--policy expects round-robin, random, or shortest-job-first.")
                }
                settings.options.policy = policy
                index += 2
            case "--seed":
                guard index + 1 < arguments.count,
                      let value = UInt64(arguments[index + 1]) else {
                    throw CLIError("--seed expects an unsigned integer.")
                }
                settings.options.seed = value
                index += 2
            case "--check":
                settings.checkOnly = true
                index += 1
            case "--json":
                settings.json = true
                index += 1
            case "--trace":
                settings.trace = true
                index += 1
            case "--stats":
                settings.stats = true
                index += 1
            default:
                throw CLIError("Unknown option: \(arguments[index])")
            }
        }
        return settings
    }

    private func parsePolicy(_ value: String) -> SchedulingPolicy? {
        switch value.lowercased() {
        case "round-robin", "roundrobin", "rr": return .roundRobin
        case "random": return .random
        case "shortest-job-first", "shortest", "sjf": return .shortestJobFirst
        default: return nil
        }
    }

    private func outcomeName(for outcome: RunOutcome) -> String {
        switch outcome {
        case .completed: return "completed"
        case .breakpoint: return "breakpoint"
        case .timeLimitExceeded: return "timeLimitExceeded"
        case .deadlock: return "deadlock"
        case .stepLimitReached: return "stepLimitReached"
        case .cancelled: return "cancelled"
        case .runtimeError: return "runtimeError"
        }
    }

    private func diagnosticStrings(for outcome: RunOutcome) -> [String] {
        switch outcome {
        case .breakpoint(let line): return ["Breakpoint hit at line \(line)."]
        case .timeLimitExceeded: return ["Time alarm exceeded."]
        case .deadlock: return ["DEADLOCK: all live processes are blocked."]
        case .stepLimitReached: return ["Step limit reached."]
        case .cancelled: return ["Simulation cancelled."]
        case .runtimeError(let message): return ["Runtime error: \(message)"]
        case .completed: return []
        }
    }

    private func exitCode(for outcome: RunOutcome) -> Int32 {
        switch outcome {
        case .completed: return 0
        case .breakpoint, .timeLimitExceeded, .stepLimitReached, .cancelled: return 2
        case .deadlock: return 3
        case .runtimeError: return 4
        }
    }

    private func emitJSON(_ object: [String: Any]) {
        do {
            let data = try JSONSerialization.data(withJSONObject: object,
                                                  options: [.prettyPrinted, .sortedKeys])
            FileHandle.standardOutput.write(data)
            FileHandle.standardOutput.write(Data([0x0A]))
        } catch {
            writeError("Could not encode JSON response: \(error)\n")
        }
    }

    private func printHelp() {
        print("""
        Multi-Pascal Mac command-line runner

        Usage:
          mpwin <program.mpf> [options]

        Options:
          --input <file|->       Load READ/READLN input; use - for stdin.
          --time-limit <n>       Stop when simulated time reaches n.
          --policy <policy>      round-robin, random, or shortest-job-first.
          --seed <n>             Set deterministic scheduler/variation seed.
          --free                 Disable simulated timing costs.
          --check                Parse and compile without executing.
          --json                 Emit machine-readable output, metrics and diagnostics.
          --trace                Write process/processor activity events to stderr.
          --stats                Write the performance statistics block to stderr.
          -h, --help             Show this help.

        Source and input files are decoded as UTF-8, with Windows-1252 and Latin-1 fallback.

        Example:
          mpwin Samples/HelloParallel.mpf --stats
        """)
    }
}

struct CLIError: Error, CustomStringConvertible {
    let message: String
    init(_ message: String) { self.message = message }
    var description: String { message }
}

exit(CLI(arguments: CommandLine.arguments).run())
