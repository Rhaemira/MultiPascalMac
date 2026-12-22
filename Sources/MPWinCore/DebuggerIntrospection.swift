// Created by Amirali Yazdani on 11/03/26.
import Foundation

/// A read-only view of one value at a debugger pause.
public struct DebugVariable: Sendable, Identifiable, Equatable {
    public let name: String
    public let scope: String
    public let type: String
    public let value: String

    public var id: String { "\(scope).\(name.lowercased())" }
}

/// Result of evaluating a watch expression without changing simulator state.
public struct DebugWatchResult: Sendable, Identifiable, Equatable {
    public let expression: String
    public let value: String
    public let error: String?

    public var id: String { expression }
}

/// Queue and receiver metadata for a channel visible from a selected process.
public struct DebugChannelState: Sendable, Identifiable, Equatable {
    public let name: String
    public let scope: String
    public let queuedValues: Int
    public let capacity: Int
    public let receiverProcessID: Int?

    public var id: String { "\(scope).\(name.lowercased())" }
}

public extension Machine {
    /// Returns local and global values for a process. Channel values are described
    /// without consuming a queued message, so inspecting a watch cannot affect a run.
    func debugVariables(for processID: Int) -> [DebugVariable] {
        guard processID >= 0, processID < processes.count else { return [] }
        let process = processes[processID]
        guard let frame = process.frames.last else { return [] }

        var visibleNames = Set<String>()
        var variables: [DebugVariable] = []
        var scope: Scope? = frame.scope

        while let currentScope = scope {
            for key in currentScope.table.keys.sorted() {
                let normalized = key.lowercased()
                guard visibleNames.insert(normalized).inserted,
                      let binding = currentScope.table[key] else { continue }

                switch binding {
                case .constant(let value, let type):
                    variables.append(DebugVariable(
                        name: key, scope: "Constant", type: Self.debugTypeName(type),
                        value: Self.debugFormat(value, type: type)))

                case .global(let reference, let type):
                    let value = debugReadValue(reference, type: type, process: process)
                    variables.append(DebugVariable(
                        name: key, scope: "Global", type: Self.debugTypeName(type),
                        value: Self.debugFormat(value, type: type)))

                case .localSlot(let slot, let type),
                     .functionResult(let slot, let type),
                     .loopIndex(let slot, let type):
                    let reference = MemoryRef.localSlot(slot, frame: process.frames.count - 1)
                    let value = debugReadValue(reference, type: type, process: process)
                    variables.append(DebugVariable(
                        name: key, scope: "Local", type: Self.debugTypeName(type),
                        value: Self.debugFormat(value, type: type)))

                case .varParam(let index, let type):
                    guard index < frame.varParams.count else { continue }
                    let value = debugReadValue(frame.varParams[index], type: type, process: process)
                    variables.append(DebugVariable(
                        name: key, scope: "Parameter", type: Self.debugTypeName(type),
                        value: Self.debugFormat(value, type: type)))

                case .typeAlias:
                    continue
                }
            }
            scope = currentScope.parent
        }

        return variables.sorted {
            if $0.scope != $1.scope { return $0.scope < $1.scope }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Returns non-consuming channel snapshots visible to a selected process.
    /// The queue length and receiver are read without dequeuing values or waking tasks.
    func debugChannelStates(for processID: Int) -> [DebugChannelState] {
        guard processID >= 0, processID < processes.count else { return [] }
        let process = processes[processID]
        guard let frame = process.frames.last else { return [] }

        var visibleNames = Set<String>()
        var channels: [DebugChannelState] = []
        var scope: Scope? = frame.scope
        let frameIndex = process.frames.count - 1

        while let currentScope = scope {
            for key in currentScope.table.keys.sorted() {
                let normalized = key.lowercased()
                guard visibleNames.insert(normalized).inserted,
                      let binding = currentScope.table[key] else { continue }

                let reference: MemoryRef
                let type: TypeInfo
                let scopeName: String
                switch binding {
                case .global(let ref, let bindingType):
                    reference = ref
                    type = bindingType
                    scopeName = "Global"
                case .localSlot(let slot, let bindingType),
                     .functionResult(let slot, let bindingType),
                     .loopIndex(let slot, let bindingType):
                    reference = .localSlot(slot, frame: frameIndex)
                    type = bindingType
                    scopeName = "Local"
                case .varParam(let index, let bindingType):
                    guard index < frame.varParams.count else { continue }
                    reference = frame.varParams[index]
                    type = bindingType
                    scopeName = "Parameter"
                case .constant, .typeAlias:
                    continue
                }

                if case .channelOf = type,
                   case .channel(let buffer) = (try? rawLoad(ref: reference, process: process)) {
                    channels.append(DebugChannelState(
                        name: key,
                        scope: scopeName,
                        queuedValues: buffer.queue.count,
                        capacity: buffer.capacity,
                        receiverProcessID: buffer.receiverProcess))
                } else if case .array(let element, let lower, let upper) = type,
                          case .channelOf = element,
                          lower.count == 1, upper.count == 1 {
                    let count = max(0, upper[0] - lower[0] + 1)
                    let stride = max(1, element.footprint)
                    for idx in 0..<min(count, 64) {
                        let elemRef = MemoryRef(segment: reference.segment, address: reference.address + idx * stride)
                        if case .channel(let buffer) = (try? rawLoad(ref: elemRef, process: process)) {
                            channels.append(DebugChannelState(
                                name: "\(key)[\(lower[0] + idx)]",
                                scope: scopeName,
                                queuedValues: buffer.queue.count,
                                capacity: buffer.capacity,
                                receiverProcessID: buffer.receiverProcess))
                        }
                    }
                }
            }
            scope = currentScope.parent
        }
        return channels.sorted {
            if $0.scope != $1.scope { return $0.scope < $1.scope }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    /// Parses and evaluates a side-effect-free Pascal expression against a process.
    /// Calls and channel reads are deliberately excluded: a watch must never advance
    /// a process, block it, write output, or consume communication data.
    func evaluateWatchExpression(_ source: String, for processID: Int) -> DebugWatchResult {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DebugWatchResult(expression: source, value: "", error: "Enter an expression.")
        }
        guard processID >= 0, processID < processes.count,
              let frame = processes[processID].frames.last else {
            return DebugWatchResult(expression: trimmed, value: "—", error: "The selected process has no live stack frame.")
        }

        do {
            var parser = try Parser(source: trimmed)
            let expression = try parser.parseCompleteExpression()
            guard isSafeWatchExpression(expression, scope: frame.scope) else {
                throw DebugWatchError.unsupported("Only variable references, literals, indexing, and arithmetic/boolean operators are supported. Routine calls and built-ins are disabled to keep watches side-effect-free.")
            }
            let type = staticType(of: expression, processes[processID])
            guard !type.isChannel else {
                throw DebugWatchError.unsupported("Channel reads are not evaluated by the watch inspector.")
            }
            let value = try evaluate(expression, processes[processID])
            return DebugWatchResult(
                expression: trimmed,
                value: Self.debugFormat(value, type: type),
                error: nil)
        } catch {
            return DebugWatchResult(
                expression: trimmed,
                value: "—",
                error: (error as? LocalizedError)?.errorDescription ?? String(describing: error))
        }
    }
}

private enum DebugWatchError: LocalizedError {
    case unsupported(String)
    var errorDescription: String? {
        switch self {
        case .unsupported(let message): return message
        }
    }
}

private extension Machine {
    func debugReadValue(_ reference: MemoryRef, type: TypeInfo,
                        process: Process, depth: Int = 0) -> Value {
        guard depth < 8 else { return .void }
        switch type {
        case .array(let element, let lower, let upper):
            let count = zip(lower, upper).reduce(1) {
                let extent = max(0, $1.1 - $1.0 + 1)
                let (product, overflow) = $0.multipliedReportingOverflow(by: extent)
                return overflow ? 0 : product
            }
            guard count > 0, count <= 512 else { return .string("[\(count) items]") }
            let stride = max(1, element.footprint)
            let values = (0..<count).map { index in
                debugReadValue(
                    MemoryRef(segment: reference.segment, address: reference.address + index * stride),
                    type: element, process: process, depth: depth + 1)
            }
            return .array(values)

        case .record(let fields):
            guard fields.count <= 128 else { return .string("[record · \(fields.count) fields]") }
            let values = fields.map { field in
                debugReadValue(
                    MemoryRef(segment: reference.segment, address: reference.address + field.offset),
                    type: field.type, process: process, depth: depth + 1)
            }
            return .record(values)

        default:
            return (try? rawLoad(ref: reference, process: process)) ?? .void
        }
    }

    func isSafeWatchExpression(_ expression: Expression, scope: Scope) -> Bool {
        switch expression {
        case .integerLiteral, .realLiteral, .stringLiteral, .booleanLiteral, .nilLiteral:
            return true
        case .identifier(let name, _):
            return scope.lookup(name) != nil
        case .unary(_, let inner, _):
            return isSafeWatchExpression(inner, scope: scope)
        case .binary(_, let lhs, let rhs, _):
            return isSafeWatchExpression(lhs, scope: scope)
                && isSafeWatchExpression(rhs, scope: scope)
        case .fieldAccess(let base, _, _), .dereference(let base, _):
            return isSafeWatchExpression(base, scope: scope)
        case .index(let base, let subscripts, _):
            return isSafeWatchExpression(base, scope: scope)
                && subscripts.allSatisfy { isSafeWatchExpression($0, scope: scope) }
        case .builtinCall, .call:
            return false
        }
    }

    static func debugTypeName(_ type: TypeInfo) -> String {
        switch type {
        case .integer: return "Integer"
        case .real: return "Real"
        case .boolean: return "Boolean"
        case .character: return "Char"
        case .spinlock: return "Spinlock"
        case .channelOf(let value): return "Channel of \(debugTypeName(value))"
        case .pointer(let value): return "^\(debugTypeName(value))"
        case .array(let element, let lower, let upper):
            let dimensions = zip(lower, upper).map { "\($0)..\($1)" }.joined(separator: ", ")
            return "Array[\(dimensions)] of \(debugTypeName(element))"
        case .record(let fields): return "Record (\(fields.count) fields)"
        }
    }

    static func debugFormat(_ value: Value, type: TypeInfo, depth: Int = 0) -> String {
        guard depth < 6 else { return "…" }
        switch (type, value) {
        case (.array(let element, let lower, _), .array(let values)):
            let preview = values.prefix(8).map { debugFormat($0, type: element, depth: depth + 1) }
            let suffix = values.count > preview.count ? ", … +\(values.count - preview.count)" : ""
            let start = lower.first ?? 0
            let indexed = preview.enumerated().map { "\(start + $0.offset): \($0.element)" }
            return "[" + indexed.joined(separator: ", ") + suffix + "]"

        case (.record(let fields), .record(let values)):
            let preview = fields.enumerated().compactMap { index, field -> String? in
                guard index < values.count else { return nil }
                return "\(field.name): \(debugFormat(values[index], type: field.type, depth: depth + 1))"
            }
            return "{" + preview.joined(separator: ", ") + "}"

        case (.channelOf, .channel(let buffer)):
            return "Channel · \(buffer.queue.count) queued"
        case (.pointer, .pointer(let pointer)):
            return pointer == nil ? "nil" : "Allocated cell"
        case (_, .void):
            return "—"
        case (_, .string(let string)):
            return "\"\(string)\""
        default:
            return Format.write(value, width: nil, decimals: nil)
        }
    }
}
