// Created by Amirali Yazdani on 10/16/26.
import Foundation

/// Address resolution, memory access and expression evaluation.
///
/// Every location is a `MemoryRef`: a shared-memory address, a slot in the running
/// process's frame, or a location inside a dereferenced pointer cell. Reading a
/// channel-typed location is a channel read, so a blocking read simply throws
/// `Suspend` and the statement is retried when the process wakes.
extension Machine {
    // MARK: - Static types

    /// The type an expression denotes, used to decide channel reads and numeric coercion.
    func staticType(of expression: Expression, _ process: Process) -> TypeInfo {
        switch expression {
        case .integerLiteral: return .integer
        case .realLiteral: return .real
        case .booleanLiteral: return .boolean
        case .stringLiteral(let text, _):
            return text.count == 1 ? .character : .array(element: .character, lower: [1], upper: [max(1, text.count)])
        case .nilLiteral: return .pointer(.integer)

        case .identifier(let name, _):
            guard let binding = process.frame.scope.lookup(name) else {
                // An unbound name can still be a parameterless function call.
                guard let index = program.routine(named: name).first else { return .integer }
                return program.routines[index].resultType
            }
            return type(of: binding)

        case .index(let base, let subscripts, _):
            let baseType = staticType(of: base, process)
            if case .pointer(let pointee) = baseType { return pointee }
            return baseType.droppingDimensions(subscripts.count)

        case .fieldAccess(let base, let name, _):
            return staticType(of: base, process).field(named: name)?.type ?? .integer

        case .dereference(let inner, _):
            let type = staticType(of: inner, process)
            if case .pointer(let target) = type { return target }
            return .integer

        case .unary(let op, _, _) where op == "chan?":
            return .boolean

        case .unary(_, let inner, _):
            return staticType(of: inner, process)

        case .binary(let op, let lhs, let rhs, _):
            if op == "=" || op == "<>" || op == "<" || op == "<=" || op == ">" || op == ">=" {
                return .boolean
            }
            if op == "and" || op == "or" || op == "xor" {
                let leftType = staticType(of: lhs, process)
                let rightType = staticType(of: rhs, process)
                return leftType == .boolean && rightType == .boolean ? .boolean : .integer
            }
            return staticType(of: lhs, process).isReal || staticType(of: rhs, process).isReal
                ? .real : .integer

        case .builtinCall(let builtin, let arguments, _):
            switch builtin {
            case .abs, .sqr:
                return arguments.first.map { staticType(of: $0, process) } ?? .integer
            case .odd, .eof, .eoln: return .boolean
            case .ord, .round, .trunc: return .integer
            case .succ, .pred:
                guard let argument = arguments.first else { return .integer }
                let argumentType = staticType(of: argument, process)
                return argumentType == .character || argumentType == .boolean ? argumentType : .integer
            case .chr: return .character
            case .sin, .cos, .exp, .ln, .sqrt, .arctan: return .real
            case .selfProcess, .myid, .seqtime: return .integer
            case .clock: return .real
            }

        case .call(let name, _, _):
            guard let index = program.routine(named: name).first else { return .integer }
            return program.routines[index].resultType
        }
    }

    private func type(of binding: Binding) -> TypeInfo {
        switch binding {
        case .global(_, let type), .constant(_, let type), .localSlot(_, let type),
             .varParam(_, let type), .functionResult(_, let type), .loopIndex(_, let type):
            return type
        case .typeAlias(let alias):
            return alias
        }
    }

    // MARK: - Addresses

    /// The location an assignable expression denotes.
    func address(of expression: Expression, _ process: Process) throws -> MemoryRef {
        switch expression {
        case .identifier(let name, let location):
            guard let binding = process.frame.scope.lookup(name) else {
                throw MPWinError.semantic(Diagnostic(.error, "Error in Variable Name", location))
            }
            switch binding {
            case .global(let ref, _): return ref
            case .localSlot(let slot, _), .functionResult(let slot, _), .loopIndex(let slot, _):
                return .localSlot(slot, frame: process.frames.count - 1)
            case .varParam(let index, _):
                guard index < process.frame.varParams.count else {
                    throw MPWinError.semantic(Diagnostic(.error,
                        "Error in the indicated expression.", location))
                }
                return process.frame.varParams[index]
            case .constant:
                throw MPWinError.semantic(Diagnostic(.error, "Error in Variable Name", location))
            case .typeAlias:
                throw MPWinError.semantic(Diagnostic(.error, "Error in Variable Name", location))
            }

        case .index(let base, let subscripts, let location):
            let baseRef = try address(of: base, process)
            let baseType = staticType(of: base, process)
            guard case .array = baseType else {
                // `p^[i]`: index through a pointer.
                if case .pointer(let pointee) = baseType {
                    guard let first = subscripts.first else {
                        throw MPWinError.semantic(Diagnostic(.error,
                            "An index expression requires at least one subscript.", location))
                    }
                    let index = try evaluate(first, process).asInteger ?? 0
                    guard index >= 0 && index < Self.maximumPointerCells else {
                        throw MPWinError.runtime(Diagnostic(.error,
                            "Pointer index is outside the supported memory safety limit.", location))
                    }
                    let stride = max(1, pointee.footprint)
                    let (displacement, overflow) = index.multipliedReportingOverflow(by: stride)
                    guard !overflow else {
                        throw MPWinError.runtime(Diagnostic(.error,
                            "Pointer index arithmetic overflowed.", location))
                    }
                    return try offset(try address(of: .dereference(base, location), process),
                                      by: displacement)
                }
                throw MPWinError.semantic(Diagnostic(.error,
                    "Error in the indicated expression.", location))
            }
            var zeroBased: [Int] = []
            var type = baseType
            for (dimension, indexExpression) in subscripts.enumerated() {
                guard case .array(_, let lower, let upper) = type else { break }
                let raw = try evaluate(indexExpression, process).asInteger ?? 0
                let low = lower[0]
                let high = upper[0]
                guard raw >= low && raw <= high else {
                    throw MPWinError.runtime(Diagnostic(.error,
                        "Subscript \(raw) is out of range; expected \(low)..\(high) on dimension \(dimension + 1)",
                        location))
                }
                zeroBased.append(raw - low)
                type = type.slicedType
            }
            guard let linearOffset = baseType.linearOffset(zeroBased) else {
                throw MPWinError.runtime(Diagnostic(.error,
                    "Subscript is out of range", location))
            }
            return try offset(baseRef, by: linearOffset)

        case .fieldAccess(let base, let name, let location):
            let baseRef = try address(of: base, process)
            guard let field = staticType(of: base, process).field(named: name) else {
                throw MPWinError.semantic(Diagnostic(.error,
                    "Error in the indicated expression.", location))
            }
            return try offset(baseRef, by: field.offset)

        case .dereference(let inner, let location):
            let pointer = try evaluate(inner, process)
            switch pointer {
            case .pointer(let box?): return MemoryRef(segment: .cell(box), address: 0)
            case .pointer(nil):
                throw MPWinError.runtime(Diagnostic(.error,
                    "Attempt to dereference a nil pointer", location))
            default:
                throw MPWinError.semantic(Diagnostic(.error,
                    "Error in the indicated expression.", location))
            }

        default:
            throw MPWinError.semantic(Diagnostic(.error,
                "Error in Variable Name", expression.location))
        }
    }

    private func offset(_ ref: MemoryRef, by amount: Int) throws -> MemoryRef {
        let (address, overflow) = ref.address.addingReportingOverflow(amount)
        guard !overflow else {
            throw MPWinError.runtime(Diagnostic(.error,
                "Memory address arithmetic overflowed.", SourceLocation(line: 0, column: 0)))
        }
        return MemoryRef(segment: ref.segment, address: address)
    }

    // MARK: - Loading and storing

    func load(ref: MemoryRef, type: TypeInfo, process: Process) throws -> Value {
        // A channel-typed location reads from the channel, which may block.
        if case .channelOf = type {
            guard case .channel(let buffer) = try rawLoad(ref: ref, process: process) else {
                throw MPWinError.runtime(Diagnostic(.error,
                    "Attempt to read a channel that is not initialised",
                    SourceLocation(line: 0, column: 0)))
            }
            return try readChannel(buffer, ref: ref, process: process)
        }
        return try aggregate(ref: ref, type: type, process: process)
    }

    private func aggregate(ref: MemoryRef, type: TypeInfo, process: Process) throws -> Value {
        switch type {
        case .array(let element, let lower, let upper):
            var values: [Value] = []
            let count = zip(lower, upper).reduce(1) { $0 * max(0, $1.1 - $1.0 + 1) }
            let stride = max(1, element.footprint)
            for index in 0..<count {
                let elementRef = MemoryRef(segment: ref.segment, address: ref.address + index * stride)
                values.append(try aggregate(ref: elementRef, type: element, process: process))
            }
            return .array(values)
        case .record(let fields):
            var values: [Value] = []
            for field in fields {
                let fieldRef = MemoryRef(segment: ref.segment, address: ref.address + field.offset)
                values.append(try aggregate(ref: fieldRef, type: field.type, process: process))
            }
            return .record(values)
        default:
            return try rawLoad(ref: ref, process: process)
        }
    }

    /// The index into `process.frames` a local reference denotes, when that frame exists.
    func frameIndex(of ref: MemoryRef, _ process: Process) -> Int? {
        guard case .local(let frame) = ref.segment,
              frame >= 0, frame < process.frames.count else { return nil }
        return frame
    }

    func rawLoad(ref: MemoryRef, process: Process) throws -> Value {
        switch ref.segment {
        case .shared:
            guard ref.address >= 0, ref.address < sharedMemory.count,
                  let value = sharedMemory[ref.address] else {
                return .void
            }
            return value
        case .local:
            guard let frame = frameIndex(of: ref, process) else { return .void }
            return slotValue(process.frames[frame], ref.address)
        case .processLocal(let owner, let frame):
            guard owner >= 0, owner < processes.count,
                  frame >= 0, frame < processes[owner].frames.count else { return .void }
            return slotValue(processes[owner].frames[frame], ref.address)
        case .cell(let box):
            return box[ref.address] ?? .void
        }
    }

    private func slotValue(_ frame: Frame, _ address: Int) -> Value {
        guard address >= 0, address < frame.slots.count, let value = frame.slots[address] else {
            return .void
        }
        return value
    }

    func rawStore(ref: MemoryRef, value: Value) {
        switch ref.segment {
        case .shared:
            if ref.address >= 0 && ref.address < sharedMemory.count {
                sharedMemory[ref.address] = value
            }
        case .cell(let box):
            box[ref.address] = value
        case .processLocal(let owner, let frame):
            guard owner >= 0, owner < processes.count,
                  frame >= 0, frame < processes[owner].frames.count,
                  ref.address >= 0, ref.address < processes[owner].frames[frame].slots.count
            else { return }
            processes[owner].frames[frame].slots[ref.address] = value
        case .local:
            break
        }
    }

    /// Stores into a process-local slot, or into shared/pointer memory for other references.
    func storeLocal(_ process: Process, _ ref: MemoryRef, value: Value) {
        guard case .local = ref.segment else {
            rawStore(ref: ref, value: value)
            return
        }
        guard let frame = frameIndex(of: ref, process),
              ref.address >= 0 && ref.address < Self.maximumPointerCells else { return }
        // Mutate in place: copying the slot array on every store made large local
        // arrays quadratic to fill.
        if process.frames[frame].slots.count <= ref.address {
            process.frames[frame].slots.append(contentsOf:
                repeatElement(nil, count: ref.address - process.frames[frame].slots.count + 1))
        }
        process.frames[frame].slots[ref.address] = value
    }

    
    func storeGlobal(_ ref: MemoryRef, type: TypeInfo, value: Value) {
        switch type {
        case .channelOf(_):
            // Every channel location must have its own buffer.
            if case .channel(_) = value {
                rawStore(ref: ref, value: value)
            } else {
                rawStore(ref: ref, value: type.defaultValue)
            }
            return

        case .array(let element, let lower, let upper):
            let count = zip(lower, upper).reduce(1) {
                $0 * max(0, $1.1 - $1.0 + 1)
            }
            let stride = max(1, element.footprint)

            // Arrays default to .void, so initialise every element
            // even when no explicit array value was supplied.
            let values: [Value]
            if case .array(let initialValues) = value {
                values = initialValues
            } else {
                values = []
            }

            for index in 0..<count {
                let elementValue: Value =
                    index < values.count
                    ? values[index]
                    : element.defaultValue

                storeGlobal(
                    MemoryRef(
                        segment: .shared,
                        address: ref.address + index * stride
                    ),
                    type: element,
                    value: elementValue
                )
            }
            return

        case .record(let fields):
            // Records also default to .void, so initialise their fields.
            let values: [Value]
            if case .record(let initialValues) = value {
                values = initialValues
            } else {
                values = []
            }

            for (index, field) in fields.enumerated() {
                let fieldValue: Value =
                    index < values.count
                    ? values[index]
                    : field.type.defaultValue

                storeGlobal(
                    MemoryRef(
                        segment: .shared,
                        address: ref.address + field.offset
                    ),
                    type: field.type,
                    value: fieldValue
                )
            }
            return

        default:
            rawStore(ref: ref, value: value)
        }
    }


    /// Assignment: `target := value`, including whole array/record copies and channel sends.
    func store(_ target: Expression, _ value: Value, _ process: Process) throws {
        let ref = try address(of: target, process)
        let type = staticType(of: target, process)
        try store(ref: ref, type: type, value: value, target: target, process: process)
    }

    func store(ref: MemoryRef, type: TypeInfo, value: Value, target: Expression,
               process: Process) throws {
        if case .channelOf = type {
            guard case .channel(let buffer) = try rawLoad(ref: ref, process: process) else {
                throw MPWinError.runtime(Diagnostic(.error,
                    "Attempt to write to a channel that is not initialised", target.location))
            }
            try sendChannel(buffer, value: value, ref: ref, target: target, process: process)
            return
        }
        let coerced = try coerce(value, to: type, at: target.location)
        switch type {
        case .array(let element, let lower, let upper):
            guard case .array(let values) = coerced else { break }
            let count = zip(lower, upper).reduce(1) { $0 * max(0, $1.1 - $1.0 + 1) }
            let stride = max(1, element.footprint)
            for index in 0..<min(count, values.count) {
                let elementRef = MemoryRef(segment: ref.segment, address: ref.address + index * stride)
                try store(ref: elementRef, type: element, value: values[index], target: target,
                          process: process)
            }
            return
        case .record(let fields):
            guard case .record(let values) = coerced else { break }
            for (index, field) in fields.enumerated() where index < values.count {
                let fieldRef = MemoryRef(segment: ref.segment, address: ref.address + field.offset)
                try store(ref: fieldRef, type: field.type, value: values[index], target: target,
                          process: process)
            }
            return
        case .spinlock:
            storeLocal(process, ref, value: .boolean(value.truthy))
            return
        default:
            break
        }
        storeLocal(process, ref, value: coerced)
    }

    private func coerce(_ value: Value, to type: TypeInfo, at location: SourceLocation) throws -> Value {
        switch type {
        case .real:
            if value.isNumeric { return .real(value.asReal) }
            throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.",
                                                 location))
        case .integer:
            if case .character(let character) = value {
                return .integer(Int(character.unicodeScalars.first?.value ?? 0))
            }
            if case .boolean(let flag) = value { return .integer(flag ? 1 : 0) }
            if value.isNumeric {
                guard let number = value.asInteger else {
                    throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
                }
                return .integer(number)
            }
            throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.", location))
        case .boolean:
            switch value {
            case .boolean: return value
            case .integer, .real: return .boolean(value.truthy)
            default:
                throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.", location))
            }
        case .spinlock:
            switch value {
            case .boolean, .integer: return .boolean(value.truthy)
            default:
                throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.", location))
            }
        case .character:
            if case .character = value { return value }
            if case .string(let string) = value, string.count == 1, let character = string.first {
                return .character(character)
            }
            throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.",
                                                 location))
        default:
            return value
        }
    }

    // MARK: - Channels

    /// Takes one packet from a channel, blocking until one arrives. Like a function result,
    /// a packet taken by a statement that later blocks is recorded, so the retried statement
    /// gets the same packet instead of consuming another one.
    func readChannel(_ buffer: ChannelBuffer, ref: MemoryRef, process: Process) throws -> Value {
        if let receiver = buffer.receiverProcess {
            guard receiver == process.id else {
                throw MPWinError.runtime(Diagnostic(.error,
                    "CHANNEL READ BY UNASSIGNED PROCESS (receiver is P\(receiver)).",
                    SourceLocation(line: 0, column: 0)))
            }
        } else {
            // A channel without an explicit Port is claimed by its first reader.
            buffer.receiverProcess = process.id
        }

        let frame = process.frames.count - 1
        let cursor = process.frames[frame].callCursor
        if cursor < process.frames[frame].callResults.count,
           let value = process.frames[frame].callResults[cursor].value {
            process.frames[frame].callCursor = process.frames[frame].callResults[cursor].next
            return value
        }
        guard !buffer.queue.isEmpty else {
            process.waitingOn = buffer
            throw Suspend.block(.channelRead(ref), readyAt: nil)
        }
        let availableAt = buffer.deliveryTimes.first ?? time
        guard availableAt <= time else {
            process.waitingOn = buffer
            throw Suspend.block(.channelRead(ref), readyAt: availableAt)
        }
        let value = buffer.queue.removeFirst()
        if !buffer.deliveryTimes.isEmpty { buffer.deliveryTimes.removeFirst() }
        chargeChannelOperation()
        let recorded = Frame.CallResult(value: value, next: cursor + 1)
        if cursor < process.frames[frame].callResults.count {
            process.frames[frame].callResults[cursor] = recorded
        } else {
            process.frames[frame].callResults.append(recorded)
        }
        process.frames[frame].callCursor = cursor + 1
        return value
    }

    /// Sends one value into the bounded channel queue. The implementation interprets
    /// the documented packet-size setting as queue capacity; overflow is diagnosed.
    func sendChannel(_ buffer: ChannelBuffer, value: Value, ref: MemoryRef,
                     target: Expression, process: Process) throws {
        guard buffer.queue.count < buffer.capacity else {
            throw MPWinError.runtime(Diagnostic(.error, "CHANNEL BUFFER OVERFLOW", target.location))
        }
        chargeChannelOperation()
        let senderProcessor = process.processor
        let receiverID = buffer.receiverProcess ?? process.id
        let receiverProcessor = receiverID >= 0 && receiverID < processes.count
            ? processes[receiverID].processor : senderProcessor
        let topology = program.architecture.topology
        let hops = topology.isSharedMemory ? 0 : topology.hopDistance(
            parameter: program.architecture.parameter,
            from: senderProcessor,
            to: receiverProcessor)
        let (delay, delayOverflow) = max(0, hops).multipliedReportingOverflow(by: timing.linkDelay)
        guard !delayOverflow else {
            throw MPWinError.runtime(Diagnostic(.error, "COMMUNICATION DELAY OVERFLOW", target.location))
        }
        let (deliveryAt, timeOverflow) = time.addingReportingOverflow(delay)
        guard !timeOverflow else {
            throw MPWinError.runtime(Diagnostic(.error, "COMMUNICATION DELAY OVERFLOW", target.location))
        }
        buffer.queue.append(value)
        buffer.deliveryTimes.append(deliveryAt)
        wakeReaders(of: buffer)
        _ = ref
    }

    private func wakeReaders(of buffer: ChannelBuffer) {
        let availableAt = buffer.deliveryTimes.first ?? time
        for other in processes where other.state == .blocked && !other.terminated {
            if case .channelRead = other.blockReason, other.waitingOn === buffer {
                if availableAt > time {
                    other.state = .delayed
                    other.readyAt = availableAt
                } else {
                    makeRunnable(other)
                }
            }
        }
    }

    private func chargeChannelOperation() {
        charge(timing.channelOperation)
    }


    // MARK: - Evaluation

    func evaluate(_ expression: Expression, _ process: Process) throws -> Value {
        // A variable reference is a load; a channel-typed reference is a channel read.
        // Constants are values, not addresses, so they must be resolved before the
        // address path (otherwise a runtime expression such as `N` in `1 to N`
        // incorrectly reports "Error in Variable Name").
        switch expression {
        case .identifier(let name, let location):
            let binding = process.frame.scope.lookup(name)
            if case .constant(let value, _)? = binding {
                return value
            }
            // Pascal calls a parameterless function without parentheses: `x := Next;`.
            if binding == nil, let index = program.routine(named: name).first,
               program.routines[index].isFunction {
                return try evaluateCall(name, [], location, process)
            }
            let ref = try address(of: expression, process)
            let type = staticType(of: expression, process)
            if case .channelOf = type {
                guard case .channel(let buffer) = try rawLoad(ref: ref, process: process) else {
                    throw MPWinError.runtime(Diagnostic(.error,
                        "Attempt to read a channel that is not initialised", expression.location))
                }
                return try readChannel(buffer, ref: ref, process: process)
            }
            return try load(ref: ref, type: type, process: process)
        case .index, .fieldAccess, .dereference:
            let ref = try address(of: expression, process)
            let type = staticType(of: expression, process)
            if case .channelOf = type {
                guard case .channel(let buffer) = try rawLoad(ref: ref, process: process) else {
                    throw MPWinError.runtime(Diagnostic(.error,
                        "Attempt to read a channel that is not initialised", expression.location))
                }
                return try readChannel(buffer, ref: ref, process: process)
            }
            return try load(ref: ref, type: type, process: process)
        default:
            break
        }

        switch expression {
        case .integerLiteral(let value, _):
            return .integer(value)
        case .realLiteral(let value, _):
            return .real(value)
        case .stringLiteral(let value, _):
            // Pascal's single-character quoted literal is a CHAR; longer quoted
            // literals are retained as strings so they can be written verbatim.
            if value.count == 1, let character = value.first {
                return .character(character)
            }
            return .string(value)
        case .booleanLiteral(let value, _):
            return .boolean(value)
        case .nilLiteral:
            return .pointer(nil)

        case .unary(let op, let inner, let location):
            return try evaluateUnary(op, inner, location, process)

        case .binary(let op, let lhs, let rhs, let location):
            return try Operations.binary(op, try evaluate(lhs, process),
                                         try evaluate(rhs, process), location)

        case .builtinCall(let builtin, let arguments, let location):
            return try evaluateBuiltin(builtin, arguments, location, process)

        case .call(let name, let arguments, let location):
            return try evaluateCall(name, arguments, location, process)

        default:
            throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.",
                                                 expression.location))
        }
    }

    private func evaluateUnary(_ op: String, _ inner: Expression, _ location: SourceLocation,
                               _ process: Process) throws -> Value {
        if op == "chan?" {
            let type = staticType(of: inner, process)
            guard case .channelOf = type else {
                throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.",
                                                     location))
            }
            let ref = try address(of: inner, process)
            guard case .channel(let buffer) = try rawLoad(ref: ref, process: process) else {
                throw MPWinError.runtime(Diagnostic(.error,
                    "Attempt to test a channel that is not initialised", location))
            }
            return .boolean(!buffer.queue.isEmpty)
        }
        let value = try evaluate(inner, process)
        switch op {
        case "-":
            switch value {
            case .integer(let number):
                let (result, overflow) = 0.subtractingReportingOverflow(number)
                guard !overflow else {
                    throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
                }
                return .integer(result)
            case .real(let number): return .real(-number)
            default:
                throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.",
                                                     location))
            }
        case "not":
            switch value {
            case .boolean(let flag): return .boolean(!flag)
            case .integer(let number): return .integer(~number)
            default:
                throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.",
                                                     location))
            }
        default:
            throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.",
                                                 location))
        }
    }

    private func evaluateCall(_ name: String, _ arguments: [Argument],
                              _ location: SourceLocation, _ process: Process) throws -> Value {
        guard let index = program.routine(named: name).first else {
            throw MPWinError.semantic(Diagnostic(.error, "Error in Variable Name", location))
        }
        let caller = process.frames.count - 1
        let slot: Int
        let cursor = process.frames[caller].callCursor
        if cursor < process.frames[caller].callResults.count {
            // The statement is being retried after a suspension.
            let recorded = process.frames[caller].callResults[cursor]
            if let value = recorded.value {
                process.frames[caller].callCursor = recorded.next
                return value
            }
            // The call never got under way (its arguments blocked): reuse its entry.
            slot = cursor
        } else {
            slot = process.frames[caller].callResults.count
            process.frames[caller].callResults.append(Frame.CallResult(value: nil, next: 0))
        }
        process.frames[caller].callCursor = slot + 1
        try performCall(process, index, arguments, returnOffset: 0, callResultIndex: slot)
        try runInline(process, depth: caller + 1)
        let recorded = process.frames[caller].callResults[slot]
        process.frames[caller].callCursor = recorded.next
        return recorded.value ?? .void
    }

    /// Runs a called function to completion inside the current statement.
    private func runInline(_ process: Process, depth: Int) throws {
        while process.frames.count > depth {
            // The scheduler only checks between statements, and this loop runs a whole
            // function inside one, so an endless loop here must check for itself.
            if isCancelled { throw Interrupt.cancelled }
            if let limit = options.timeLimit, time >= limit { throw Interrupt.timeLimitExceeded }
            let frame = process.frames[process.frames.count - 1]
            let routine = program.routines[frame.routine]
            guard frame.op < routine.code.count else {
                try leaveRoutine(process)
                continue
            }
            let op = routine.code[frame.op]
            let line = frame.op < routine.lines.count ? routine.lines[frame.op] : 0
            let activityStart = processorClocks[min(max(process.processor, 0), processorClocks.count - 1)]
            do {
                let frameIndex = beginStatement(process)
                try step(process, op, line: line)
                endStatement(process, frameIndex)
                recordInlineExecution(process, op: op, line: line, startTime: activityStart)
            } catch let suspend as Suspend {
                recordInlineActivity(process, op: op, line: line, startTime: activityStart)
                // The function's frames stay on the stack: on resume the process finishes
                // the function, records its result in the caller's frame and retries the
                // caller's statement, which then replays that result (see `evaluateCall`).
                process.resumePending = false
                throw suspend
            }
        }
    }

    private func evaluateBuiltin(_ builtin: Builtin, _ arguments: [Expression],
                                 _ location: SourceLocation, _ process: Process) throws -> Value {
        func argument(_ index: Int) throws -> Value {
            guard index < arguments.count else {
                throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.",
                                                     location))
            }
            return try evaluate(arguments[index], process)
        }
        func checkedInteger(_ number: Double) throws -> Int {
            let rounded = number
            guard rounded.isFinite, rounded >= Double(Int.min), rounded < Double(Int.max) else {
                throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
            }
            return Int(rounded)
        }
        func checkedReal(_ number: Double) throws -> Double {
            guard number.isFinite else {
                throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
            }
            return number
        }
        switch builtin {
        case .selfProcess:
            // MPWin's %SELF denotes the processor executing the current process.
            return .integer(process.processor)
        case .myid:
            // %MYID denotes the simulator process identifier.
            return .integer(process.id)
        case .clock:
            let processor = min(max(process.processor, 0), processorClocks.count - 1)
            return .real(Double(processorClocks[processor]))
        case .seqtime:
            return .integer(metrics.sequentialTime)

        case .abs:
            switch try argument(0) {
            case .integer(let number):
                guard number != Int.min else {
                    throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
                }
                return .integer(abs(number))
            case .real(let number): return .real(abs(number))
            default:
                throw MPWinError.semantic(Diagnostic(.error, "ABS requires an integer or real expression.", location))
            }
        case .sqr:
            switch try argument(0) {
            case .integer(let number):
                let (result, overflow) = number.multipliedReportingOverflow(by: number)
                guard !overflow else {
                    throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
                }
                return .integer(result)
            case .real(let number): return .real(try checkedReal(number * number))
            default:
                throw MPWinError.semantic(Diagnostic(.error, "SQR requires an integer or real expression.", location))
            }
        case .odd:
            guard case .integer(let number) = try argument(0) else {
                throw MPWinError.semantic(Diagnostic(.error, "ODD requires an integer expression.", location))
            }
            return .boolean(number % 2 != 0)
        case .chr:
            guard case .integer(let code) = try argument(0),
                  let scalar = UnicodeScalar(code) else {
                throw MPWinError.semantic(Diagnostic(.error, "CHR requires a valid ordinal integer.", location))
            }
            return .character(Character(scalar))
        case .ord:
            switch try argument(0) {
            case .integer(let number): return .integer(number)
            case .boolean(let flag): return .integer(flag ? 1 : 0)
            case .character(let character):
                return .integer(Int(character.unicodeScalars.first?.value ?? 32))
            case .string(let string) where string.count == 1:
                return .integer(Int(string.unicodeScalars.first?.value ?? 32))
            default:
                throw MPWinError.semantic(Diagnostic(.error, "ORD requires an ordinal expression.", location))
            }
        case .succ, .pred:
            let value = try argument(0)
            let isSuccessor: Bool
            if case .succ = builtin { isSuccessor = true } else { isSuccessor = false }
            switch value {
            case .integer(let number):
                let result = isSuccessor
                    ? number.addingReportingOverflow(1)
                    : number.subtractingReportingOverflow(1)
                guard !result.overflow else {
                    throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
                }
                return .integer(result.partialValue)
            case .character(let character):
                guard let scalar = character.unicodeScalars.first,
                      character.unicodeScalars.count == 1 else {
                    throw MPWinError.runtime(Diagnostic(.error, "Ordinal character is out of range.", location))
                }
                let next: UInt32
                if isSuccessor {
                    guard scalar.value < 0x10FFFF else {
                        throw MPWinError.runtime(Diagnostic(.error, "Ordinal character is out of range.", location))
                    }
                    next = scalar.value + 1
                } else {
                    guard scalar.value > 0 else {
                        throw MPWinError.runtime(Diagnostic(.error, "Ordinal character is out of range.", location))
                    }
                    next = scalar.value - 1
                }
                guard let nextScalar = UnicodeScalar(next) else {
                    throw MPWinError.runtime(Diagnostic(.error, "Ordinal character is out of range.", location))
                }
                return .character(Character(nextScalar))
            case .boolean(let flag):
                if isSuccessor, !flag { return .boolean(true) }
                if !isSuccessor, flag { return .boolean(false) }
                throw MPWinError.runtime(Diagnostic(.error, "Boolean ordinal value is out of range.", location))
            default:
                throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.", location))
            }
        case .round:
            return .integer(try checkedInteger((try argument(0).asReal).rounded()))
        case .trunc:
            return .integer(try checkedInteger((try argument(0).asReal).rounded(.towardZero)))
        case .sin:
            return .real(try checkedReal(sin(try argument(0).asReal)))
        case .cos:
            return .real(try checkedReal(cos(try argument(0).asReal)))
        case .exp:
            return .real(try checkedReal(exp(try argument(0).asReal)))
        case .ln:
            let value = try argument(0).asReal
            guard value > 0 else {
                throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
            }
            return .real(try checkedReal(log(value)))
        case .sqrt:
            let value = try argument(0).asReal
            guard value >= 0 else {
                throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
            }
            return .real(try checkedReal(value.squareRoot()))
        case .arctan:
            return .real(try checkedReal(atan(try argument(0).asReal)))
        case .eof:
            return .boolean(atEndOfInput)
        case .eoln:
            return .boolean(atEndOfLine)
        }
    }
}
