// Created by Amirali Yazdani on 10/16/26.
import Foundation

/// Flattens a parsed `CompiledUnit` into per-routine op arrays with resolved scopes,
/// types, global addresses and jump targets.
public struct Loader {
    /// Safety cap for a single program's simulated memory. This prevents malformed
    /// source from trying to allocate billions of host-side Value cells at compile time.
    private static let maximumMemoryWords = 1_000_000

    private let unit: CompiledUnit
    private var typeAliases: [String: TypeInfo] = [:]
    private var constants: [String: Binding] = [:]
    private var nextAddress = 0
    private var globalSegment: [Segment] = []
    /// Main program is routine 0; declared routines follow at 1...n.
    private var routineIndexByName: [String: [Int]] = [:]

    public init(unit: CompiledUnit) {
        self.unit = unit
    }

    public static func load(_ unit: CompiledUnit) throws -> CompiledProgram {
        var loader = Loader(unit: unit)
        return try loader.build()
    }

    // MARK: - Build

    private mutating func build() throws -> CompiledProgram {
        try validateTopLevelDeclarations()

        // 1. Constants are populated before resolving named types because array
        // bounds and other type expressions may legally refer to earlier constants.
        // Values only need literal/previous-constant evaluation at this stage;
        // explicit constant type annotations are resolved once aliases are available.
        for declaration in unit.constants {
            let value = try constantValue(declaration.value)
            constants[declaration.name.lowercased()] = .constant(value, typeOfLiteral(value))
        }

        // 2. Named types, so aliases may reference constants used in their bounds.
        for declaration in unit.types {
            typeAliases[declaration.name.lowercased()] = try resolve(declaration.type)
        }

        // Resolve any explicit constant type annotations now that named types exist.
        for declaration in unit.constants {
            guard let binding = constants[declaration.name.lowercased()] else { continue }
            let value: Value
            switch binding {
            case .constant(let v, _): value = v
            default: continue
            }
            let type = try declaration.type.map { try resolve($0) } ?? typeOfLiteral(value)
            constants[declaration.name.lowercased()] = .constant(value, type)
        }

        // 3. Globals occupy contiguous shared addresses.
        var globalTable: [String: Binding] = constants
        for declaration in unit.globals {
            let type = try resolve(declaration.type)
            let footprint = max(1, type.footprint)
            for name in declaration.names {
                guard footprint <= Self.maximumMemoryWords - nextAddress else {
                    throw MPWinError.semantic(Diagnostic(.error,
                        "Storage overflow: program memory exceeds the supported limit of 1,000,000 words.",
                        .unknown))
                }
                let ref = MemoryRef(segment: .shared, address: nextAddress)
                globalTable[name.lowercased()] = .global(ref, type)
                for _ in 0..<footprint {
                    globalSegment.append(.shared)
                    nextAddress += 1
                }
            }
        }
        let globalScope = Scope(table: globalTable, parent: nil)

        // 4. Routine name index, using final (post-main-insertion) indices.
        for (offset, routine) in unit.routines.enumerated() {
            routineIndexByName[routine.name.lowercased(), default: []].append(offset + 1)
        }

        // 5. Compile declared routines, then prepend the main program.
        var compiled: [CompiledRoutine] = []
        for routine in unit.routines {
            compiled.append(try compileRoutine(routine, parent: globalScope))
        }
        let mainRoutine = try compileMain(globalScope: globalScope)

        // StatementCompiler works with a value-copy of Loader, so executable-line
        // annotations recorded during code generation do not flow back into this
        // Loader instance. Derive the authoritative set from the final source map
        // instead: every emitted instruction with a positive source line is a valid
        // breakpoint location. This also covers procedure bodies and generated loop
        // instructions without relying on mutable side-channel bookkeeping.
        let allRoutines = [mainRoutine] + compiled
        let executableLines = Set(allRoutines.flatMap(\.lines).filter { $0 > 0 })

        let architecture = try unit.architecture.map { spec in
            let total = spec.topology.processorCount(parameter: spec.parameter)
            guard spec.parameter > 0 else {
                throw MPWinError.semantic(Diagnostic(.error,
                    "Multicomputer architecture parameters must be positive integer values",
                    spec.location))
            }
            guard total <= 512 else {
                throw MPWinError.semantic(Diagnostic(.error,
                    "Multicomputer architecture parameters must be positive integer values",
                    spec.location))
            }
            return spec
        } ?? ArchitectureSpec(topology: .shared, parameter: 512, location: .unknown)

        return CompiledProgram(
            name: unit.programName,
            architecture: architecture,
            routines: allRoutines,
            mainRoutine: 0,
            globalScope: globalScope,
            globalFootprint: nextAddress,
            globalSegment: globalSegment,
            sourceLines: unit.sourceLines,
            executableLines: executableLines
        )
    }

    // MARK: - Types

    private mutating func resolve(_ node: TypeNode) throws -> TypeInfo {
        switch node {
        case .integer: return .integer
        case .real: return .real
        case .boolean: return .boolean
        case .char: return .character
        case .spinlock: return .spinlock
        case .channelOf(let element, let location):
            let resolvedElement = try resolve(element)
            if resolvedElement.containsChannel {
                throw MPWinError.semantic(Diagnostic(.error,
                    "One of the following illegal use of channel: nested channel definition, indexing a channel, applying a field selector to a channel.",
                    location))
            }
            return .channelOf(resolvedElement)
        case .pointer(let target, _):
            return .pointer(try resolve(target))
        case .named(let name, let location):
            if let alias = typeAliases[name.lowercased()] { return alias }
            throw MPWinError.semantic(Diagnostic(.error,
                "The identifier must be a \"Type Identifier\".", location))
        case .array(let lowers, let uppers, let elementNode, let location):
            let element = try resolve(elementNode)
            guard lowers.count == uppers.count, !lowers.isEmpty else {
                throw MPWinError.semantic(Diagnostic(.error,
                    "The bounds of the index in the array definition exhibits one of the following errors: lower exveeds upper bound, types of bounds do not much, type is real, index range exceedsthe limit 32767.",
                    location))
            }
            var lowerBounds: [Int] = []
            var upperBounds: [Int] = []
            for (lower, upper) in zip(lowers, uppers) {
                let upperValue = try constantInteger(upper, location)
                let lowerValue = try lower.map { try constantInteger($0, location) } ?? -32768
                guard upperValue >= lowerValue,
                      upperValue >= -32767 && upperValue <= 32767,
                      lowerValue >= -32767 && lowerValue <= 32767 else {
                    throw MPWinError.semantic(Diagnostic(.error,
                        "The bounds of the index in the array definition exhibits one of the following errors: lower exveeds upper bound, types of bounds do not much, type is real, index range exceedsthe limit 32767.",
                        location))
                }
                lowerBounds.append(lowerValue)
                upperBounds.append(upperValue)
            }
            var footprint = max(1, element.footprint)
            for (low, high) in zip(lowerBounds, upperBounds) {
                let extent = high - low + 1
                let (next, overflow) = footprint.multipliedReportingOverflow(by: extent)
                guard !overflow && next <= Self.maximumMemoryWords else {
                    throw MPWinError.semantic(Diagnostic(.error,
                        "Storage overflow: array type exceeds the supported limit of 1,000,000 words.",
                        location))
                }
                footprint = next
            }
            return .array(element: element, lower: lowerBounds, upper: upperBounds)
        case .record(let fields, let location):
            var resolved: [RecordField] = []
            var offset = 0
            for field in fields {
                let type = try resolve(field.type)
                for name in field.names {
                    let footprint = max(1, type.footprint)
                    guard footprint <= Self.maximumMemoryWords - offset else {
                        throw MPWinError.semantic(Diagnostic(.error,
                            "Storage overflow: record type exceeds the supported limit of 1,000,000 words.",
                            location))
                    }
                    resolved.append(RecordField(name: name, offset: offset, type: type))
                    offset += footprint
                }
            }
            guard !resolved.isEmpty else {
                throw MPWinError.semantic(Diagnostic(.error, "Record Has Too Many Components", location))
            }
            return .record(resolved)
        }
    }

    private func constantInteger(_ expression: Expression, _ location: SourceLocation) throws -> Int {
        let value = try constantValue(expression)
        switch value {
        case .integer(let result): return result
        case .boolean(let flag): return flag ? 1 : 0
        case .character(let ch): return Int(ch.unicodeScalars.first?.value ?? 0)
        default:
            throw MPWinError.semantic(Diagnostic(.error,
                "The bounds of the index in the array definition exhibits one of the following errors: lower exveeds upper bound, types of bounds do not much, type is real, index range exceedsthe limit 32767.",
                location))
        }
    }

    private func constantValue(_ expression: Expression) throws -> Value {
        switch expression {
        case .integerLiteral(let value, _):
            return .integer(value)
        case .realLiteral(let value, _):
            return .real(value)
        case .stringLiteral(let value, _):
            if value.count == 1, let character = value.first {
                return .character(character)
            }
            // Multi-character/empty literals are retained for output constants;
            // they are not a general mutable STRING type in the recovered dialect.
            return .string(value)
        case .booleanLiteral(let value, _):
            return .boolean(value)
        case .nilLiteral:
            return .void
        case .identifier(let name, let location):
            if case .constant(let value, _)? = constants[name.lowercased()] { return value }
            throw MPWinError.semantic(Diagnostic(.error,
                "Constants must be defined by a literal or a previously defined constant identifier.",
                location))
        case .unary("-", let inner, let location):
            switch try constantValue(inner) {
            case .integer(let value):
                guard value != Int.min else {
                    throw MPWinError.semantic(Diagnostic(.error, "Integer constant overflow.", location))
                }
                return .integer(-value)
            case .real(let value): return .real(-value)
            default:
                throw MPWinError.semantic(Diagnostic(.error,
                    "Error in the indicated expression.", location))
            }
        case .unary("+", let inner, _):
            return try constantValue(inner)
        case .unary("not", let inner, let location):
            switch try constantValue(inner) {
            case .boolean(let value): return .boolean(!value)
            case .integer(let value): return .integer(~value)
            default:
                throw MPWinError.semantic(Diagnostic(.error,
                    "Error in the indicated expression.", location))
            }
        case .binary(let op, let lhs, let rhs, let location):
            let left = try constantValue(lhs)
            let right = try constantValue(rhs)
            return try Operations.binary(op, left, right, location)
        case .builtinCall(.abs, let args, let location):
            guard args.count == 1, case .integer(let value) = try constantValue(args[0]) else {
                throw MPWinError.semantic(Diagnostic(.error, "Error in the indicated expression.", location))
            }
            guard value != Int.min else {
                throw MPWinError.runtime(Diagnostic(.error, "EXPRESSION EVALUATION OVERFLOW", location))
            }
            return .integer(abs(value))
        default:
            throw MPWinError.semantic(Diagnostic(.error,
                "Constants must be defined by a literal or a previously defined constant identifier.",
                expression.location))
        }
    }

    private func typeOfLiteral(_ value: Value) -> TypeInfo {
        switch value {
        case .integer: return .integer
        case .real: return .real
        case .boolean: return .boolean
        case .character: return .character
        default: return .integer
        }
    }

    // MARK: - Declaration validation

    private func typeLocation(_ node: TypeNode) -> SourceLocation {
        switch node {
        case .named(_, let location), .integer(let location), .real(let location),
             .boolean(let location), .char(let location), .channelOf(_, let location),
             .spinlock(let location), .array(_, _, _, let location),
             .record(_, let location), .pointer(_, let location):
            return location
        }
    }

    private func validateTopLevelDeclarations() throws {
        var declarations: [String: SourceLocation] = [:]
        func add(_ name: String, at location: SourceLocation) throws {
            let key = name.lowercased()
            guard declarations[key] == nil else {
                throw MPWinError.semantic(Diagnostic(.error,
                    "Duplicate declaration of '\(name)'.", location))
            }
            declarations[key] = location
        }

        for declaration in unit.constants {
            try add(declaration.name, at: declaration.value.location)
        }
        for declaration in unit.types {
            try add(declaration.name, at: typeLocation(declaration.type))
        }
        for declaration in unit.globals {
            for name in declaration.names {
                try add(name, at: typeLocation(declaration.type))
            }
        }
        for routine in unit.routines {
            try add(routine.name, at: routine.location)
        }
    }

    // MARK: - Routine compilation

    private mutating func compileRoutine(_ routine: RoutineDecl, parent: Scope) throws -> CompiledRoutine {
        var table: [String: Binding] = [:]
        var slot = 0
        var valueParams = 0
        var varParams = 0
        var resultSlot: Int?
        var resultType: TypeInfo = .integer
        var parameters: [RoutineParameter] = []

        func insertLocalName(_ name: String, binding: Binding, at location: SourceLocation) throws {
            let key = name.lowercased()
            guard table[key] == nil else {
                throw MPWinError.semantic(Diagnostic(.error,
                    "Duplicate declaration of '\(name)' in routine '\(routine.name)'.", location))
            }
            if case .constant? = parent.lookup(key) {
                throw MPWinError.semantic(Diagnostic(.error,
                    "A local declaration cannot shadow constant '\(name)'.", location))
            }
            if case .typeAlias? = parent.lookup(key) {
                throw MPWinError.semantic(Diagnostic(.error,
                    "A variable cannot shadow type identifier '\(name)'.", location))
            }
            table[key] = binding
        }

        for param in routine.params {
            let type = try resolve(param.type)
            if (param.isChannel || type.containsChannel) && !param.isVar {
                throw MPWinError.semantic(Diagnostic(.error,
                    "Channel parameters must be declared VAR.", routine.location))
            }
            let binding: Binding
            if param.isVar {
                binding = .varParam(varParams, type)
                varParams += 1
            } else {
                binding = .localSlot(slot, type)
                slot += max(1, type.footprint)
                valueParams += 1
            }
            try insertLocalName(param.name, binding: binding, at: typeLocation(param.type))
            parameters.append(RoutineParameter(name: param.name, binding: binding))
        }
        for local in routine.locals {
            let type = try resolve(local.type)
            for name in local.names {
                try insertLocalName(name, binding: .localSlot(slot, type), at: typeLocation(local.type))
                slot += max(1, type.footprint)
            }
        }
        if routine.isFunction {
            resultType = try routine.resultType.map { try resolve($0) } ?? typeOfLiteral(.integer(0))
            resultSlot = slot
            try insertLocalName(routine.name, binding: .functionResult(slot, resultType), at: routine.location)
            slot += max(1, resultType.footprint)
        }

        guard slot >= 0 && slot <= Self.maximumMemoryWords else {
            throw MPWinError.semantic(Diagnostic(.error,
                "Storage overflow: routine frame exceeds the supported limit of 1,000,000 words.",
                routine.location))
        }
        let scope = Scope(table: table, parent: parent)
        var compiler = StatementCompiler(
            loader: self,
            scope: scope,
            slotCount: slot,
            functionResultType: resultType
        )
        try compiler.compile(routine.body ?? [])

        return CompiledRoutine(
            name: routine.name,
            isFunction: routine.isFunction,
            resultType: resultType,
            code: compiler.code,
            lines: compiler.lines,
            scope: scope,
            localCount: compiler.slotCount,
            paramCount: valueParams,
            parameters: parameters,
            resultSlot: resultSlot,
            location: routine.location
        )
    }

    private mutating func compileMain(globalScope: Scope) throws -> CompiledRoutine {
        var compiler = StatementCompiler(loader: self, scope: globalScope, slotCount: 0,
                                         functionResultType: .integer)
        try compiler.compile(unit.body)
        return CompiledRoutine(
            name: unit.programName,
            isFunction: false,
            resultType: .integer,
            code: compiler.code,
            lines: compiler.lines,
            scope: globalScope,
            localCount: compiler.slotCount,
            paramCount: 0,
            parameters: [],
            resultSlot: nil,
            location: .unknown
        )
    }

    // MARK: - Services for StatementCompiler

    fileprivate mutating func typeInfo(for node: TypeNode) throws -> TypeInfo {
        try resolve(node)
    }

    fileprivate mutating func validateAssignment(_ target: Expression, _ value: Expression,
                                                 scope: Scope) throws {
        let targetType = try writableTargetType(target, scope: scope)
        let expectedType: TypeInfo
        if case .channelOf(let elementType) = targetType {
            expectedType = elementType
        } else {
            expectedType = targetType
        }
        let valueType = try expressionType(value, scope: scope)
        guard isAssignable(valueType, to: expectedType) else {
            throw MPWinError.semantic(Diagnostic(.error,
                "Cannot assign value of type \(valueType) to \(expectedType).", value.location))
        }
    }

    fileprivate mutating func validateBooleanCondition(_ expression: Expression,
                                                        scope: Scope) throws {
        let type = try expressionType(expression, scope: scope)
        guard type == .boolean else {
            throw MPWinError.semantic(Diagnostic(.error,
                "A condition must have BOOLEAN type.", expression.location))
        }
    }

    fileprivate mutating func validateExpression(_ expression: Expression,
                                                 scope: Scope) throws -> TypeInfo {
        try expressionType(expression, scope: scope)
    }

    fileprivate func isOrdinalType(_ type: TypeInfo) -> Bool {
        type == .integer || type == .character || type == .boolean
    }

    fileprivate mutating func validateLockTarget(_ target: Expression, scope: Scope) throws {
        let targetType = try writableTargetType(target, scope: scope)
        guard targetType == .spinlock else {
            throw MPWinError.semantic(Diagnostic(.error,
                "LOCK and UNLOCK require a SPINLOCK variable.", target.location))
        }
    }

    fileprivate mutating func validatePointerTarget(_ target: Expression, scope: Scope) throws {
        let targetType = try writableTargetType(target, scope: scope)
        guard case .pointer = targetType else {
            throw MPWinError.semantic(Diagnostic(.error,
                "NEW and DISPOSE can be used only with pointer variables.", target.location))
        }
    }

    fileprivate mutating func validateIntegerExpression(_ expression: Expression, message: String, scope: Scope) throws {
        let type = try expressionType(expression, scope: scope)
        guard type == .integer else {
            throw MPWinError.semantic(Diagnostic(.error, message, expression.location))
        }
    }

    fileprivate mutating func validatePortExpression(_ expression: Expression, scope: Scope) throws {
        let targetType = try writableTargetType(expression, scope: scope)
        guard targetType.containsChannel else {
            throw MPWinError.semantic(Diagnostic(.error,
                "A PORT specification must reference a channel variable or channel array.", expression.location))
        }
    }

    fileprivate func resolveOrdinalLoopVariable(_ variable: String, at location: SourceLocation, scope: Scope) throws -> (Binding, TypeInfo) {
        guard let existing = scope.lookup(variable) else {
            throw MPWinError.semantic(Diagnostic(.error, "Error in Variable Name", location))
        }
        let loopType = bindingType(existing)
        guard isOrdinalType(loopType) else {
            throw MPWinError.semantic(Diagnostic(.error,
                "A FOR loop variable must have an ordinal type (INTEGER, CHAR, or BOOLEAN).", location))
        }
        switch existing {
        case .global, .localSlot, .varParam, .functionResult, .loopIndex:
            return (existing, loopType)
        case .constant, .typeAlias:
            throw MPWinError.semantic(Diagnostic(.error, "Error in Variable Name", location))
        }
    }

    fileprivate mutating func validateLoopBounds(_ initial: Expression, _ final: Expression,
                                                 expectedType: TypeInfo, at location: SourceLocation,
                                                 scope: Scope) throws {
        let initType = try expressionType(initial, scope: scope)
        let finalType = try expressionType(final, scope: scope)
        guard initType == expectedType && finalType == expectedType else {
            throw MPWinError.semantic(Diagnostic(.error,
                "Loop bounds must match the loop control variable type.", location))
        }
    }

    fileprivate mutating func validateReadTargets(_ targets: [Expression], scope: Scope) throws {
        for target in targets {
            let targetType = try writableTargetType(target, scope: scope)
            guard targetType == .integer || targetType == .real || targetType == .character else {
                throw MPWinError.semantic(Diagnostic(.error,
                    "READ and READLN support INTEGER, REAL, and CHAR targets.", target.location))
            }
        }
    }

    fileprivate mutating func validateWriteItems(_ items: [WriteItem], scope: Scope) throws {
        for item in items {
            _ = try expressionType(item.value, scope: scope)
            if let width = item.width {
                let widthType = try expressionType(width, scope: scope)
                guard widthType == .integer else {
                    throw MPWinError.semantic(Diagnostic(.error,
                        "In a statement of the form WRITE(V:X:Y) or WRITE(V:X) both expressions X and Y must be INTEGER.",
                        width.location))
                }
            }
            if let decimals = item.decimals {
                let decimalsType = try expressionType(decimals, scope: scope)
                guard decimalsType == .integer else {
                    throw MPWinError.semantic(Diagnostic(.error,
                        "In a statement of the form WRITE(V:X:Y) or WRITE(V:X) both expressions X and Y must be INTEGER.",
                        decimals.location))
                }
            }
        }
    }

    private mutating func rawBaseType(_ expression: Expression, scope: Scope) throws -> TypeInfo? {
        switch expression {
        case .identifier(let name, _):
            guard let binding = scope.lookup(name) else { return nil }
            return bindingType(binding)
        case .fieldAccess(let base, let field, _):
            let baseType = try rawBaseType(base, scope: scope)
            return baseType?.field(named: field)?.type
        case .index(let base, let indices, _):
            guard let baseType = try rawBaseType(base, scope: scope) else { return nil }
            if case .pointer(let pointee) = baseType { return pointee }
            return baseType.droppingDimensions(indices.count)
        case .dereference(let pointer, _):
            guard case .pointer(let pointee) = try rawBaseType(pointer, scope: scope) else { return nil }
            return pointee
        default:
            return nil
        }
    }

    fileprivate mutating func validateRoutineCall(_ name: String, arguments: [Argument],
                                                  location: SourceLocation, scope: Scope,
                                                  expressionUse: Bool) throws -> TypeInfo {
        guard let index = routineIndex(named: name),
              let declaration = routineDeclaration(at: index) else {
            throw MPWinError.semantic(Diagnostic(.error,
                "Undefined routine '\(name)'.", location))
        }
        guard declaration.isFunction == expressionUse else {
            let shape = expressionUse ? "A procedure cannot be used as an expression." :
                                        "A function must be used as an expression."
            throw MPWinError.semantic(Diagnostic(.error, shape, location))
        }
        guard declaration.params.count == arguments.count else {
            throw MPWinError.semantic(Diagnostic(.error,
                "Wrong argument count in call to '\(name)'. Expected \(declaration.params.count), got \(arguments.count).",
                location))
        }
        for (parameter, argument) in zip(declaration.params, arguments) {
            let expected = try resolve(parameter.type)
            let actual = try expressionType(argument.value, scope: scope)
            if parameter.isVar {
                let actualTarget = try writableTargetType(argument.value, scope: scope)
                guard actualTarget == expected else {
                    throw MPWinError.semantic(Diagnostic(.error,
                        "Wrong argument type for VAR parameter '\(parameter.name)' in call to '\(name)'.",
                        argument.value.location))
                }
            } else if !isAssignable(actual, to: expected) {
                throw MPWinError.semantic(Diagnostic(.error,
                    "Wrong argument type for parameter '\(parameter.name)' in call to '\(name)'.",
                    argument.value.location))
            }
        }
        return try declaration.resultType.map { try resolve($0) } ?? .integer
    }

    private func routineDeclaration(at index: Int) -> RoutineDecl? {
        let offset = index - 1
        guard offset >= 0, offset < unit.routines.count else { return nil }
        return unit.routines[offset]
    }

    private func bindingType(_ binding: Binding) -> TypeInfo {
        switch binding {
        case .global(_, let type), .constant(_, let type), .localSlot(_, let type),
             .varParam(_, let type), .typeAlias(let type), .functionResult(_, let type),
             .loopIndex(_, let type): return type
        }
    }

    fileprivate func isAssignable(_ actual: TypeInfo, to expected: TypeInfo) -> Bool {
        actual == expected || (actual == .integer && expected == .real) ||
            (actual == .pointer(.integer) && { if case .pointer = expected { return true }; return false }())
    }

    private mutating func expressionType(_ expression: Expression, scope: Scope) throws -> TypeInfo {
        switch expression {
        case .integerLiteral: return .integer
        case .realLiteral: return .real
        case .stringLiteral(let value, _): return value.count == 1 ? .character : .array(element: .character, lower: [1], upper: [value.count])
        case .booleanLiteral: return .boolean
        case .nilLiteral: return .pointer(.integer)
        case .identifier(let name, let location):
            guard let binding = scope.lookup(name) else {
                if let index = routineIndex(named: name),
                   let declaration = routineDeclaration(at: index), declaration.isFunction {
                    guard declaration.params.isEmpty else {
                        throw MPWinError.semantic(Diagnostic(.error,
                            "Function '\(name)' requires \(declaration.params.count) argument(s).", location))
                    }
                    return try declaration.resultType.map { try resolve($0) } ?? .integer
                }
                throw MPWinError.semantic(Diagnostic(.error, "Undefined identifier '\(name)'.", location))
            }
            if case .typeAlias = binding {
                throw MPWinError.semantic(Diagnostic(.error, "Type identifier '\(name)' is not a value.", location))
            }
            let type = bindingType(binding)
            if case .channelOf(let elementType) = type { return elementType }
            return type
        case .unary(let operation, let operand, let location):
            let type = try expressionType(operand, scope: scope)
            switch operation.lowercased() {
            case "+", "-":
                guard type.isNumeric else {
                    throw MPWinError.semantic(Diagnostic(.error, "Unary '\(operation)' requires a numeric operand.", location))
                }
                return type
            case "not":
                guard type == .boolean || type == .integer else {
                    throw MPWinError.semantic(Diagnostic(.error, "NOT requires BOOLEAN or INTEGER.", location))
                }
                return type
            case "chan?":
                let targetType: TypeInfo
                do {
                    targetType = try writableTargetType(operand, scope: scope)
                } catch {
                    throw MPWinError.semantic(Diagnostic(.error, "CHAN? requires a channel variable.", location))
                }
                guard case .channelOf = targetType else {
                    throw MPWinError.semantic(Diagnostic(.error, "CHAN? requires a channel variable.", location))
                }
                return .boolean
            default:
                throw MPWinError.semantic(Diagnostic(.error, "Invalid unary operator '\(operation)'.", location))
            }
        case .binary(let operation, let lhs, let rhs, let location):
            let left = try expressionType(lhs, scope: scope)
            let right = try expressionType(rhs, scope: scope)
            switch operation.lowercased() {
            case "+", "-", "*":
                guard left.isNumeric && right.isNumeric else {
                    throw MPWinError.semantic(Diagnostic(.error, "Operator '\(operation)' requires numeric operands.", location))
                }
                return left == .real || right == .real ? .real : .integer
            case "/":
                guard left.isNumeric && right.isNumeric else {
                    throw MPWinError.semantic(Diagnostic(.error, "Operator '/' requires numeric operands.", location))
                }
                return .real
            case "div", "mod", "shl", "shr":
                guard left == .integer && right == .integer else {
                    throw MPWinError.semantic(Diagnostic(.error, "Operator '\(operation)' requires INTEGER operands.", location))
                }
                return .integer
            case "and", "or", "xor":
                guard (left == .integer && right == .integer) || (left == .boolean && right == .boolean) else {
                    throw MPWinError.semantic(Diagnostic(.error, "Operator '\(operation)' requires matching INTEGER or BOOLEAN operands.", location))
                }
                return left
            case "=", "<>", "<", "<=", ">", ">=":
                let comparable = (left.isNumeric && right.isNumeric) || left == right &&
                    (left == .boolean || left == .character)
                guard comparable else {
                    throw MPWinError.semantic(Diagnostic(.error, "Incompatible types for comparison.", location))
                }
                return .boolean
            default:
                throw MPWinError.semantic(Diagnostic(.error, "Invalid operator '\(operation)'.", location))
            }
        case .fieldAccess(let base, let field, let location):
            let type = try expressionType(base, scope: scope)
            if case .channelOf = try rawBaseType(base, scope: scope) {
                throw MPWinError.semantic(Diagnostic(.error,
                    "One of the following illegal use of channel: nested channel definition, indexing a channel, applying a field selector to a channel.",
                    location))
            }
            guard let match = type.field(named: field) else {
                throw MPWinError.semantic(Diagnostic(.error, "Unknown record field '\(field)'.", location))
            }
            if case .channelOf(let elementType) = match.type { return elementType }
            return match.type
        case .index(let base, let indices, let location):
            let type = try expressionType(base, scope: scope)
            if case .channelOf = try rawBaseType(base, scope: scope) {
                throw MPWinError.semantic(Diagnostic(.error,
                    "One of the following illegal use of channel: nested channel definition, indexing a channel, applying a field selector to a channel.",
                    location))
            }
            if case .pointer(let target) = type, indices.count == 1 {
                let indexType = try expressionType(indices[0], scope: scope)
                guard indexType == .integer else {
                    throw MPWinError.semantic(Diagnostic(.error, "Pointer indices must be INTEGER.", indices[0].location))
                }
                if case .channelOf(let elementType) = target { return elementType }
                return target
            }
            guard case .array = type, indices.count == type.rank else {
                throw MPWinError.semantic(Diagnostic(.error, "Invalid array subscript count.", location))
            }
            for index in indices {
                let indexType = try expressionType(index, scope: scope)
                guard isOrdinalType(indexType) else {
                    throw MPWinError.semantic(Diagnostic(.error, "Array indices must be an ordinal type (INTEGER, CHAR, or BOOLEAN).", index.location))
                }
            }
            let resultType = type.droppingDimensions(indices.count)
            if case .channelOf(let elementType) = resultType { return elementType }
            return resultType
        case .dereference(let pointer, let location):
            let type = try expressionType(pointer, scope: scope)
            if case .channelOf = try rawBaseType(pointer, scope: scope) {
                throw MPWinError.semantic(Diagnostic(.error,
                    "One of the following illegal use of channel: nested channel definition, indexing a channel, applying a field selector to a channel.",
                    location))
            }
            guard case .pointer(let pointee) = type else {
                throw MPWinError.semantic(Diagnostic(.error, "Cannot dereference a non-pointer value.", location))
            }
            if case .channelOf(let elementType) = pointee { return elementType }
            return pointee
        case .builtinCall(let builtin, let arguments, let location):
            let expectedCount: Int
            switch builtin {
            case .selfProcess, .myid, .clock, .seqtime, .eof, .eoln: expectedCount = 0
            default: expectedCount = 1
            }
            guard arguments.count == expectedCount else {
                throw MPWinError.semantic(Diagnostic(.error, "Wrong argument count for built-in function.", location))
            }
            let types = try arguments.map { try expressionType($0, scope: scope) }
            switch builtin {
            case .selfProcess, .myid, .seqtime: return .integer
            case .clock: return .real
            case .eof, .eoln: return .boolean
            case .odd:
                guard types[0] == .integer else { throw MPWinError.semantic(Diagnostic(.error, "ODD requires INTEGER.", location)) }
                return .boolean
            case .chr:
                guard types[0] == .integer else { throw MPWinError.semantic(Diagnostic(.error, "CHR requires INTEGER.", location)) }
                return .character
            case .ord:
                guard types[0] == .integer || types[0] == .character || types[0] == .boolean else {
                    throw MPWinError.semantic(Diagnostic(.error, "ORD requires an ordinal value.", location))
                }
                return .integer
            case .abs, .sqr:
                guard types[0].isNumeric else {
                    throw MPWinError.semantic(Diagnostic(.error, "ABS/SQR require an INTEGER or REAL expression.", location))
                }
                return types[0]
            case .succ, .pred:
                guard types[0] == .integer || types[0] == .character || types[0] == .boolean else {
                    throw MPWinError.semantic(Diagnostic(.error, "SUCC/PRED require an ordinal argument.", location))
                }
                return types[0]
            case .round, .trunc:
                guard types[0].isNumeric else { throw MPWinError.semantic(Diagnostic(.error, "ROUND/TRUNC require numeric arguments.", location)) }
                return .integer
            case .sin, .cos, .exp, .ln, .sqrt, .arctan:
                guard types[0].isNumeric else { throw MPWinError.semantic(Diagnostic(.error, "Mathematical function requires a numeric argument.", location)) }
                return .real
            }
        case .call(let name, let arguments, let location):
            return try validateRoutineCall(name, arguments: arguments, location: location,
                                           scope: scope, expressionUse: true)
        }
    }

    private mutating func writableTargetType(_ target: Expression, scope: Scope) throws -> TypeInfo {
        switch target {
        case .identifier(let name, let location):
            guard let binding = scope.lookup(name) else {
                throw MPWinError.semantic(Diagnostic(.error, "Undefined identifier '\(name)'.", location))
            }
            switch binding {
            case .global, .localSlot, .varParam, .functionResult: return bindingType(binding)
            case .constant:
                throw MPWinError.semantic(Diagnostic(.error, "Cannot assign to constant '\(name)'.", location))
            case .loopIndex:
                throw MPWinError.semantic(Diagnostic(.error, "Cannot assign to a read-only loop index '\(name)'.", location))
            case .typeAlias:
                throw MPWinError.semantic(Diagnostic(.error, "A type identifier is not assignable.", location))
            }
        case .fieldAccess(let base, let field, let location):
            _ = try writableTargetType(base, scope: scope)
            let baseType = try expressionType(base, scope: scope)
            if case .channelOf = try rawBaseType(base, scope: scope) {
                throw MPWinError.semantic(Diagnostic(.error,
                    "One of the following illegal use of channel: nested channel definition, indexing a channel, applying a field selector to a channel.",
                    location))
            }
            guard let result = baseType.field(named: field) else {
                throw MPWinError.semantic(Diagnostic(.error, "Unknown record field '\(field)'.", location))
            }
            return result.type
        case .index(let base, let indices, let location):
            _ = try writableTargetType(base, scope: scope)
            let baseType = try expressionType(base, scope: scope)
            if case .channelOf = try rawBaseType(base, scope: scope) {
                throw MPWinError.semantic(Diagnostic(.error,
                    "One of the following illegal use of channel: nested channel definition, indexing a channel, applying a field selector to a channel.",
                    location))
            }
            if case .pointer(let targetType) = baseType, indices.count == 1 {
                guard try expressionType(indices[0], scope: scope) == .integer else {
                    throw MPWinError.semantic(Diagnostic(.error, "Pointer indices must be INTEGER.", indices[0].location))
                }
                return targetType
            }
            guard case .array = baseType, indices.count == baseType.rank else {
                throw MPWinError.semantic(Diagnostic(.error, "Invalid array assignment target.", location))
            }
            for index in indices where !isOrdinalType(try expressionType(index, scope: scope)) {
                throw MPWinError.semantic(Diagnostic(.error, "Array indices must be an ordinal type (INTEGER, CHAR, or BOOLEAN).", index.location))
            }
            return baseType.droppingDimensions(indices.count)
        case .dereference(let pointer, let location):
            let type = try expressionType(pointer, scope: scope)
            if case .channelOf = try rawBaseType(pointer, scope: scope) {
                throw MPWinError.semantic(Diagnostic(.error,
                    "One of the following illegal use of channel: nested channel definition, indexing a channel, applying a field selector to a channel.",
                    location))
            }
            guard case .pointer(let pointee) = type else {
                throw MPWinError.semantic(Diagnostic(.error, "Cannot assign through a non-pointer value.", location))
            }
            return pointee
        default:
            throw MPWinError.semantic(Diagnostic(.error, "The left side of an assignment must be writable.", target.location))
        }
    }

    fileprivate func routineIndex(named name: String) -> Int? {
        routineIndexByName[name.lowercased()]?.first
    }


}

// MARK: - Statement compiler

/// Emits a flat op array for one routine, resolving scopes and back-patching jumps.
struct StatementCompiler {
    var loader: Loader
    var scope: Scope
    var slotCount: Int
    var functionResultType: TypeInfo
    /// Non-zero while compiling a spawned FORALL body. Nested FOR loops must use
    /// private loop slots instead of accidentally sharing a global loop variable.
    var parallelDepth: Int = 0
    var code: [Op] = []
    var lines: [Int] = []

    // MARK: Emission

    @discardableResult
    private mutating func emit(_ op: Op, _ line: Int) -> Int {
        code.append(op)
        lines.append(line)
        return code.count - 1
    }

    @discardableResult
    private mutating func emit(_ op: Op, _ location: SourceLocation) -> Int {
        emit(op, location.line)
    }

    /// Reserves an op index so a spawned body can be compiled at fixed offsets.
    private mutating func reserve(_ location: SourceLocation) -> Int {
        emit(.noop, location)
    }

    private mutating func patchJump(_ index: Int, to target: Int) {
        if case .jump = code[index] { code[index] = .jump(target) }
    }

    private mutating func patchJumpIfFalse(_ index: Int, to target: Int) {
        if case .jumpIfFalse(let condition, _) = code[index] {
            code[index] = .jumpIfFalse(condition, target)
        }
    }

    // MARK: Entry

    mutating func compile(_ statements: [Statement]) throws {
        try compileBlock(statements, scope: scope)
    }

    /// Compiles a statement list, honouring a leading `Var ... begin` declaration block.
    private mutating func compileBlock(_ statements: [Statement], scope blockScope: Scope) throws {
        var rest = statements[statements.startIndex...]
        if case .declarationBlock(let decls, let blockLocation) = rest.first {
            var table: [String: Binding] = [:]
            var slots: [(String, TypeInfo)] = []
            for decl in decls {
                let type = try loader.typeInfo(for: decl.type)
                for name in decl.names {
                    let key = name.lowercased()
                    guard table[key] == nil else {
                        throw MPWinError.semantic(Diagnostic(.error,
                            "Duplicate declaration of '\(name)' in block scope.", blockLocation))
                    }
                    if case .constant? = blockScope.lookup(key) {
                        throw MPWinError.semantic(Diagnostic(.error,
                            "A local declaration cannot shadow constant '\(name)'.", blockLocation))
                    }
                    table[key] = .localSlot(slotCount, type)
                    slots.append((name, type))
                    slotCount += max(1, type.footprint)
                }
            }
            let inner = Scope(table: table, parent: blockScope)
            emit(.declareBlock(inner, slots), blockLocation.line)
            rest = rest.dropFirst()
            try compileBlock(Array(rest), scope: inner)
            emit(.leaveBlock, blockLocation.line)
            return
        }
        for statement in rest {
            try compile(statement, scope: blockScope)
        }
    }

    // MARK: Statements

    private mutating func compile(_ statement: Statement, scope blockScope: Scope) throws {
        switch statement {
        case .empty:
            break

        case .declarationBlock:
            throw MPWinError.semantic(Diagnostic(.error, "Error in Variable Name", statement.location))

        case .compound(let list, _):
            try compileBlock(list, scope: blockScope)

        case .assignment(let target, let value, let line):
            try loader.validateAssignment(target, value, scope: blockScope)
            emit(.assign(target, value), line)

        case .procedureCall(let callee, let line):
            try compileCall(callee, location: line, scope: blockScope)

        case .if(let condition, let thenBranch, let elseBranch, let line):
            try loader.validateBooleanCondition(condition, scope: blockScope)
            let skipElse = emit(.jumpIfFalse(condition, 0), line)
            try compile(thenBranch, scope: blockScope)
            if let elseBranch {
                let skipEnd = emit(.jump(0), line)
                patchJumpIfFalse(skipElse, to: code.count)
                try compile(elseBranch, scope: blockScope)
                patchJump(skipEnd, to: code.count)
            } else {
                patchJumpIfFalse(skipElse, to: code.count)
            }

        case .while(let condition, let body, let line):
            try loader.validateBooleanCondition(condition, scope: blockScope)
            let top = code.count
            let exitJump = emit(.jumpIfFalse(condition, 0), line)
            try compile(body, scope: blockScope)
            emit(.jump(top), line)
            patchJumpIfFalse(exitJump, to: code.count)

        case .repeat(let body, let condition, let line):
            try loader.validateBooleanCondition(condition, scope: blockScope)
            let top = code.count
            try compileBlock(body, scope: blockScope)
            emit(.jumpIfFalse(condition, top), line)

        case .for(let variable, let initial, let final, let ascending, let body, let line):
            try compileFor(variable, initial, final, ascending, body, line: line, scope: blockScope)

        case .case(let subject, let branches, let line):
            let subjectType = try loader.validateExpression(subject, scope: blockScope)
            for (label, _) in branches {
                if let label {
                    let labelType = try loader.validateExpression(label, scope: blockScope)
                    guard loader.isAssignable(labelType, to: subjectType) || loader.isAssignable(subjectType, to: labelType) else {
                        throw MPWinError.semantic(Diagnostic(.error, "CASE labels must match the subject type.", label.location))
                    }
                }
            }
            let dispatch = reserve(line)
            var arms: [CaseArm] = []
            var defaultTarget: Int?
            var exits: [Int] = []
            for (label, branchBody) in branches {
                if let label {
                    arms.append(CaseArm(value: label, target: code.count))
                } else {
                    defaultTarget = code.count
                }
                try compileBlock(branchBody, scope: blockScope)
                exits.append(emit(.jump(0), line))
            }
            let end = code.count
            for exit in exits { patchJump(exit, to: end) }
            code[dispatch] = .caseDispatch(subject, arms, defaultTarget: defaultTarget)

        case .with(_, _, let line):
            // Never compile a WITH statement as though its record namespace were
            // applied when that semantic feature has not been implemented.
            throw MPWinError.semantic(Diagnostic(.error,
                "WITH statements are not supported: record-field namespace resolution is not implemented.",
                line))

        case .forall(let header, let body, let line):
            try compileSpawn(header: header, body: body, line: line, scope: blockScope)

        case .fork(let spawn, let line):
            try compileFork(spawn, processor: spawn.processor, line: line, scope: blockScope, tracksForJoin: true)

        case .allocate(let processor, let spawn, let line):
            try compileFork(spawn, processor: processor, line: line, scope: blockScope, tracksForJoin: false)

        case .port(let ports, let body, let line):
            try compileFork(ProcessSpawn(ports: ports, body: body), processor: nil, line: line,
                            scope: blockScope, tracksForJoin: false)

        case .join(let line):
            emit(.join, line)

        case .duration(let value, let line):
            try loader.validateIntegerExpression(value, message: "DURATION requires an INTEGER expression.", scope: blockScope)
            emit(.duration(value), line)

        case .lock(let target, let line):
            try loader.validateLockTarget(target, scope: blockScope)
            emit(.lock(target), line)

        case .unlock(let target, let line):
            try loader.validateLockTarget(target, scope: blockScope)
            emit(.unlock(target), line)

        case .seqoff(let line):
            emit(.seqoff, line)

        case .seqon(let line):
            emit(.seqon, line)

        case .read(let targets, let newline, let line):
            try loader.validateReadTargets(targets, scope: blockScope)
            emit(.read(targets, newline), line)

        case .write(let items, let newline, let line):
            try loader.validateWriteItems(items, scope: blockScope)
            emit(.write(items, newline), line)

        case .pointerNew(let target, let line):
            try loader.validatePointerTarget(target, scope: blockScope)
            emit(.newPointer(target), line)

        case .pointerDispose(let target, let line):
            try loader.validatePointerTarget(target, scope: blockScope)
            emit(.dispose(target), line)

        }
    }

    // MARK: Loops

    private func bindingType(_ binding: Binding) -> TypeInfo {
        switch binding {
        case .global(_, let type), .constant(_, let type), .localSlot(_, let type),
             .varParam(_, let type), .typeAlias(let type), .functionResult(_, let type),
             .loopIndex(_, let type):
            return type
        }
    }

    private mutating func compileFor(_ variable: String, _ initial: Expression, _ final: Expression,
                                     _ ascending: Bool, _ body: Statement, line: SourceLocation,
                                     scope blockScope: Scope) throws {
        // The loop variable keeps the binding it already has, so Pascal's semantics
        // (a shared variable is modified) are preserved.
        var table: [String: Binding] = [:]
        let privateLoop = parallelDepth > 0
        let (existing, loopType) = try loader.resolveOrdinalLoopVariable(variable, at: line, scope: blockScope)
        try loader.validateLoopBounds(initial, final, expectedType: loopType, at: line, scope: blockScope)
        if !privateLoop {
            table[variable.lowercased()] = existing
        } else {
            // A nested FOR loop has a private index to avoid mutating a shared
            // variable from several simulated processes, but it retains the
            // declared ordinal type (CHAR/BOOLEAN as well as INTEGER).
            table[variable.lowercased()] = .loopIndex(slotCount, loopType)
            slotCount += 1
        }
        let limitSlot = slotCount
        slotCount += 1
        table["__mp_limit"] = .localSlot(limitSlot, loopType)
        let loopScope = Scope(table: table, parent: blockScope)

        emit(.enterScope(loopScope), line)
        emit(.assign(.identifier(variable, line), initial), line)
        emit(.assign(.identifier("__mp_limit", line), final), line)

        let top = code.count
        let reference = Expression.identifier(variable, line)
        let limit = Expression.identifier("__mp_limit", line)
        let continueWhile: Expression = ascending
            ? .binary("<=", reference, limit, line)
            : .binary(">=", reference, limit, line)
        let exitJump = emit(.jumpIfFalse(continueWhile, 0), line)
        try compile(body, scope: loopScope)

        // Do not increment once more after the terminal value. Apart from
        // matching Pascal FOR semantics, this avoids overflow at Int.max and
        // avoids asking SUCC(TRUE) or SUCC('…') beyond the selected range.
        let hasNext: Expression = ascending
            ? .binary("<", reference, limit, line)
            : .binary(">", reference, limit, line)
        let finishJump = emit(.jumpIfFalse(hasNext, 0), line)
        let step: Expression = .builtinCall(ascending ? .succ : .pred, [reference], line)
        emit(.assign(reference, step), line)
        emit(.jump(top), line)
        let finish = code.count
        patchJumpIfFalse(exitJump, to: finish)
        patchJumpIfFalse(finishJump, to: finish)
        emit(.leaveScope, line)
    }

    // MARK: Calls

    private mutating func compileCall(_ callee: Expression, location: SourceLocation,
                                      scope blockScope: Scope) throws {
        guard case .call(let name, let args, _) = callee else {
            throw MPWinError.semantic(Diagnostic(.error,
                "Only a procedure call may appear as a standalone statement.", location))
        }
        let _ = try loader.validateRoutineCall(name, arguments: args, location: location,
                                               scope: blockScope, expressionUse: false)
        guard let index = loader.routineIndex(named: name) else {
            throw MPWinError.semantic(Diagnostic(.error, "Undefined routine '\(name)'.", location))
        }
        emit(.call(index, args, name), location.line)
    }

    // MARK: Process spawning

    /// Peels any nested `(@proc)` / `(Port ...)` statement modifiers so all of them
    /// apply to the spawned process instead of nesting extra spawns.
    private func peelSpawnModifiers(
        initialProcessor: Expression?,
        initialPorts: [Expression],
        body: Statement
    ) -> (processor: Expression?, ports: [Expression], body: Statement) {
        var processor = initialProcessor
        var ports = initialPorts
        var effectiveBody = body
        while true {
            switch effectiveBody {
            case .allocate(let proc, let spawn, _):
                processor = proc
                ports.append(contentsOf: spawn.ports)
                effectiveBody = spawn.body
            case .port(let list, let inner, _):
                ports.append(contentsOf: list)
                effectiveBody = inner
            default:
                return (processor, ports, effectiveBody)
            }
        }
    }

    private mutating func compileSpawn(header: ForallHeader, body: Statement, line: SourceLocation,
                                       scope blockScope: Scope) throws {
        let peeled = peelSpawnModifiers(initialProcessor: nil, initialPorts: [], body: body)
        let processor = peeled.processor
        let ports = peeled.ports
        let effectiveBody = peeled.body

        let (_, loopType) = try loader.resolveOrdinalLoopVariable(header.indexVariable, at: line, scope: blockScope)
        try loader.validateLoopBounds(header.initial, header.final, expectedType: loopType, at: line, scope: blockScope)
        if let grouping = header.grouping {
            try loader.validateIntegerExpression(grouping,
                message: "The expression following the keyword \"GROUPING\" must evaluate to an integer.",
                scope: blockScope)
        }

        let indexSlot = slotCount
        slotCount += 1
        let bodyScope = Scope(
            table: [header.indexVariable.lowercased(): .loopIndex(indexSlot, loopType)],
            parent: blockScope
        )

        if let processor {
            try loader.validateIntegerExpression(processor,
                message: "Processor allocation (@) requires an INTEGER expression.",
                scope: bodyScope)
        }
        for port in ports {
            try loader.validatePortExpression(port, scope: bodyScope)
        }

        // Reserve the FORALL op, then put a parent-only jump before the inline child body.
        // The spawned process starts at `bodyStart`; the parent advances into the jump.
        let spawnIndex = reserve(line)
        let skipBody = emit(.jump(0), line)
        let bodyStart = code.count
        let savedParallelDepth = parallelDepth
        parallelDepth += 1
        defer { parallelDepth = savedParallelDepth }
        try compile(effectiveBody, scope: bodyScope)
        let bodyEnd = code.count
        emit(.spawnEnd, line)
        patchJump(skipBody, to: code.count)

        code[spawnIndex] = .forall(ForallOp(
            indexVariable: header.indexVariable,
            indexType: loopType,
            initial: header.initial,
            final: header.final,
            grouping: header.grouping,
            processor: processor,
            ports: ports,
            bodyScope: bodyScope,
            indexSlot: indexSlot,
            bodyStart: bodyStart,
            bodyEnd: bodyEnd
        ))
    }

    private mutating func compileFork(_ spawn: ProcessSpawn, processor: Expression?,
                                      line: SourceLocation, scope blockScope: Scope,
                                      tracksForJoin: Bool) throws {
        let peeled = peelSpawnModifiers(
            initialProcessor: processor ?? spawn.processor,
            initialPorts: spawn.ports,
            body: spawn.body
        )
        let resolvedProcessor = peeled.processor
        let resolvedPorts = peeled.ports
        let effectiveBody = peeled.body

        if let resolvedProcessor {
            try loader.validateIntegerExpression(resolvedProcessor,
                message: "Processor allocation (@) requires an INTEGER expression.",
                scope: blockScope)
        }
        for port in resolvedPorts {
            try loader.validatePortExpression(port, scope: blockScope)
        }

        if case .procedureCall(let callee, let callLocation) = effectiveBody {
            guard case .call(let name, let args, _) = callee else {
                throw MPWinError.semantic(Diagnostic(.error,
                    "Only a procedure call may appear as a standalone statement.", callLocation))
            }
            let _ = try loader.validateRoutineCall(name, arguments: args, location: callLocation,
                                                   scope: blockScope, expressionUse: false)
            guard let index = loader.routineIndex(named: name) else {
                throw MPWinError.semantic(Diagnostic(.error, "Undefined routine '\(name)'.", callLocation))
            }
            emit(.fork(ForkOp(
                processor: resolvedProcessor,
                ports: resolvedPorts,
                bodyScope: blockScope,
                bodyStart: 0,
                bodyEnd: 0,
                callIndex: index,
                callArguments: args,
                callName: name,
                sourceLine: line.line,
                tracksForJoin: tracksForJoin
            )), line)
            return
        }

        let spawnIndex = reserve(line)
        let skipBody = emit(.jump(0), line)
        let bodyStart = code.count
        try compile(effectiveBody, scope: blockScope)
        emit(.spawnEnd, line)
        patchJump(skipBody, to: code.count)
        code[spawnIndex] = .fork(ForkOp(
            processor: resolvedProcessor,
            ports: resolvedPorts,
            bodyScope: blockScope,
            bodyStart: bodyStart,
            bodyEnd: code.count - 1,
            callIndex: nil,
            callArguments: [],
            callName: nil,
            sourceLine: line.line,
            tracksForJoin: tracksForJoin
        ))
    }
}
