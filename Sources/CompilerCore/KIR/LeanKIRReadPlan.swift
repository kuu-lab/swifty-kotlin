struct LeanKIRReadPlan: Equatable {
    struct Instruction: Equatable {
        let operands: [Int?]
        let branch: Int?
        let fallthroughIndex: Int?
    }

    enum Failure: Error, Equatable {
        case missingFunction(KIRDeclID)
        case locationCountMismatch
        case missingExpression(KIRExprID)
        case unsupportedInstruction(index: Int, KIRInstruction)
        case runtimeUnavailable
        case invalidTable
        case invalidPlan
    }

    let functionID: KIRDeclID
    // Operand IDs index expressionIDs. Edge IDs and instruction rows index the original function body and locations.
    let expressionIDs: [KIRExprID]
    let instructions: [Instruction]

    static func read(functionID: KIRDeclID, in arena: KIRArena) throws -> Self {
        let input = try KIRReadInput(functionID: functionID, arena: arena)
        let output = try LeanParser.kirReadPlan(input.words)
        return try Self(output: output, input: input)
    }

    private init(output: [UInt64], input: KIRReadInput) throws {
        guard output.starts(with: input.words) else { throw Failure.invalidPlan }
        var words = output.dropFirst(input.words.count).makeIterator()
        guard words.next() == UInt64(input.operandCounts.count) else { throw Failure.invalidPlan }

        functionID = input.functionID
        expressionIDs = input.expressionIDs

        func readIndex(limit: Int) throws -> Int? {
            guard let word = words.next() else { throw Failure.invalidPlan }
            if word == .max { return nil }
            guard word < UInt64(limit) else { throw Failure.invalidPlan }
            return Int(word)
        }

        let instructionCount = input.operandCounts.count
        instructions = try input.operandCounts.map { count in
            let branch = try readIndex(limit: instructionCount)
            let next = try readIndex(limit: instructionCount)
            let operands = try (0..<count).map { _ in
                try readIndex(limit: input.expressionIDs.count)
            }
            return Instruction(operands: operands, branch: branch, fallthroughIndex: next)
        }
        guard words.next() == nil else { throw Failure.invalidPlan }
    }
}

struct KIRReadInput {
    private enum Opcode: UInt64 {
        case nop, beginBlock, endBlock, label, jump, jumpIfEqual, constValue, binary, unary,
             nullAssert, call, virtualCall, jumpIfNotNull, copy, storeGlobal, loadGlobal, rethrow,
             returnIfEqual, returnUnit, returnValue
    }

    let functionID: KIRDeclID
    let expressionIDs: [KIRExprID]
    let operandCounts: [Int]
    let words: [UInt64]

    init(functionID: KIRDeclID, arena: KIRArena) throws {
        guard case let .function(function)? = arena.decl(functionID) else {
            throw LeanKIRReadPlan.Failure.missingFunction(functionID)
        }
        guard function.body.count == function.instructionLocations.count else {
            throw LeanKIRReadPlan.Failure.locationCountMismatch
        }
        var body: [UInt64] = []
        var references: Set<KIRExprID> = []
        var counts: [Int] = []
        for (index, instruction) in function.body.enumerated() {
            let row = try Self.row(for: instruction, at: index)
            body += [row.opcode.rawValue, Self.id(row.label), UInt64(row.operands.count)]
            for operand in row.operands {
                if let operand { references.insert(operand) }
                body.append(Self.id(operand?.rawValue))
            }
            counts.append(row.operands.count)
            body.append(UInt64(row.attributes.count))
            body += row.attributes
            body += Self.range(function.instructionLocations[index])
        }

        self.functionID = functionID
        expressionIDs = references.sorted { $0.rawValue < $1.rawValue }
        operandCounts = counts
        let flags = UInt64(function.isSuspend ? 1 : 0)
            | (function.isInline ? 2 : 0) | (function.isInlineOnly ? 4 : 0)
            | (function.isTailrec ? 8 : 0)
        var words = [
            1, Self.id(functionID.rawValue), Self.id(function.symbol.rawValue),
            Self.id(function.name.rawValue), Self.id(function.returnType.rawValue), flags,
        ]
        words += Self.range(function.sourceRange)
        words.append(UInt64(function.params.count))
        for parameter in function.params {
            words += [Self.id(parameter.symbol.rawValue), Self.id(parameter.type.rawValue)]
        }
        words.append(UInt64(expressionIDs.count))
        for expressionID in expressionIDs {
            guard let kind = arena.expr(expressionID) else {
                throw LeanKIRReadPlan.Failure.missingExpression(expressionID)
            }
            words += [Self.id(expressionID.rawValue), Self.id(arena.exprType(expressionID)?.rawValue)]
            words += Self.value(kind)
        }
        words.append(UInt64(counts.count))
        words += body
        self.words = words
    }

    private struct Row {
        let opcode: Opcode
        let label: Int32?
        let operands: [KIRExprID?]
        let attributes: [UInt64]

        init(_ opcode: Opcode, label: Int32? = nil, _ operands: [KIRExprID?] = [], _ attributes: [UInt64] = []) {
            self.opcode = opcode
            self.label = label
            self.operands = operands
            self.attributes = attributes
        }
    }

    private static func row(for instruction: KIRInstruction, at index: Int) throws -> Row {
        switch instruction {
        case .nop: Row(.nop)
        case .beginBlock: Row(.beginBlock)
        case .endBlock: Row(.endBlock)
        case let .label(label): Row(.label, label: label)
        case let .jump(target) where target >= 0: Row(.jump, label: target)
        case let .jumpIfEqual(lhs, rhs, target): Row(.jumpIfEqual, label: target, [lhs, rhs])
        case let .constValue(result, kind): Row(.constValue, [result], value(kind))
        case let .binary(op, lhs, rhs, result): Row(.binary, [lhs, rhs, result], [binary(op)])
        case let .unary(op, operand, result): Row(.unary, [operand, result], [unary(op)])
        case let .nullAssert(operand, result): Row(.nullAssert, [operand, result])
        case let .call(symbol, callee, arguments, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType):
            Row(.call, [result, thrownResult] + arguments.map(Optional.some), [
                id(symbol?.rawValue), id(callee.rawValue), canThrow ? 1 : 0,
                isSuperCall ? 1 : 0, id(qualifiedSuperType?.rawValue),
            ])
        case let .virtualCall(symbol, callee, receiver, arguments, result, canThrow, thrownResult, dispatch):
            Row(.virtualCall, [result, thrownResult, receiver] + arguments.map(Optional.some), [
                id(symbol?.rawValue), id(callee.rawValue), canThrow ? 1 : 0,
            ] + dispatchWords(dispatch))
        case let .jumpIfNotNull(value, target): Row(.jumpIfNotNull, label: target, [value])
        case let .copy(from, to): Row(.copy, [from, to])
        case let .storeGlobal(value, symbol): Row(.storeGlobal, [value], [id(symbol.rawValue)])
        case let .loadGlobal(result, symbol): Row(.loadGlobal, [result], [id(symbol.rawValue)])
        case let .rethrow(value): Row(.rethrow, [value])
        case let .returnIfEqual(lhs, rhs): Row(.returnIfEqual, [lhs, rhs])
        case .returnUnit: Row(.returnUnit)
        case let .returnValue(value): Row(.returnValue, [value])
        case .jump, .nonLocalReturn, .beginNonLocalReturnScope, .endNonLocalReturnScope,
             .resumeNonLocalReturn, .beginFinallyCleanup, .endFinallyCleanup, .beginFinallyGuard, .endFinallyGuard:
            throw LeanKIRReadPlan.Failure.unsupportedInstruction(index: index, instruction)
        }
    }

    private static func id(_ raw: Int32?) -> UInt64 {
        raw.map { UInt64(UInt32(bitPattern: $0)) } ?? .max
    }

    private static func range(_ range: SourceRange?) -> [UInt64] {
        guard let range else { return [.max] }
        return [
            id(range.start.file.rawValue), UInt64(bitPattern: Int64(range.start.offset)),
            id(range.end.file.rawValue), UInt64(bitPattern: Int64(range.end.offset)),
        ]
    }

    private static func value(_ kind: KIRExprKind) -> [UInt64] {
        switch kind {
        case let .intLiteral(value): [0, UInt64(bitPattern: value)]
        case let .longLiteral(value): [1, UInt64(bitPattern: value)]
        case let .uintLiteral(value): [2, value]
        case let .ulongLiteral(value): [3, value]
        case let .floatLiteral(value): [4, value.bitPattern]
        case let .doubleLiteral(value): [5, value.bitPattern]
        case let .charLiteral(value): [6, UInt64(value)]
        case let .boolLiteral(value): [7, value ? 1 : 0]
        case let .stringLiteral(value): [8, id(value.rawValue)]
        case let .symbolRef(value): [9, id(value.rawValue)]
        case let .externSymbolAddress(value): [10, id(value.rawValue)]
        case let .temporary(value): [11, id(value)]
        case .null: [12, 0]
        case .unit: [13, 0]
        }
    }

    private static func binary(_ op: KIRBinaryOp) -> UInt64 {
        switch op {
        case .add: 0
        case .subtract: 1
        case .multiply: 2
        case .divide: 3
        case .modulo: 4
        case .equal: 5
        case .notEqual: 6
        case .lessThan: 7
        case .lessOrEqual: 8
        case .greaterThan: 9
        case .greaterOrEqual: 10
        case .logicalAnd: 11
        case .logicalOr: 12
        }
    }

    private static func unary(_ op: KIRUnaryOp) -> UInt64 {
        switch op {
        case .not: 0
        case .unaryPlus: 1
        case .unaryMinus: 2
        }
    }

    private static func dispatchWords(_ dispatch: KIRDispatchKind) -> [UInt64] {
        switch dispatch {
        case let .vtable(slot):
            [0, UInt64(bitPattern: Int64(slot)), 0]
        case let .itable(interfaceSlot, methodSlot):
            [1, UInt64(bitPattern: Int64(interfaceSlot)), UInt64(bitPattern: Int64(methodSlot))]
        case let .itableDynamic(interfaceTypeID, methodSlot):
            [2, UInt64(bitPattern: interfaceTypeID), UInt64(bitPattern: Int64(methodSlot))]
        }
    }
}
