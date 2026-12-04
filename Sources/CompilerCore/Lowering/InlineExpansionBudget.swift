private enum InlineBudgetOperation: UInt64 {
    case consumeWork = 0
    case enter = 1
    case leave = 2
    case permitsOutput = 3
    case permitsAdditional = 4
}

final class InlineExpansionBudget {
    struct Limits {
        var work = 1_000_000
        var instructions = 100_000
        var expressions = 200_000
        var nesting = 128
    }

    let limits: Limits
    private let initialExpressionCount: Int
    private(set) var work = 0
    private var nesting = 0
    var ancestry: [SymbolID] = []
    var inlineSymbols: Set<SymbolID> = []

    init(arena: KIRArena, limits: Limits = Limits()) {
        self.limits = limits
        initialExpressionCount = arena.expressions.count
    }

    private func leanOperation(
        _ operation: InlineBudgetOperation,
        arena: KIRArena? = nil,
        symbol: SymbolID? = nil,
        bodyCount: Int = 0,
        isInline: Bool = false,
        count: Int = 0,
        outputCount: Int = 0
    ) -> [UInt64]? {
        let includesAncestry = operation == .enter || operation == .leave
        let inputAncestry = includesAncestry ? ancestry : []
        let scalarValues: [Int] = [
            Int(operation.rawValue),
            limits.work, limits.instructions, limits.expressions, limits.nesting,
            work, nesting, arena.map { $0.expressions.count - initialExpressionCount } ?? 0,
            Int(UInt32(bitPattern: symbol?.rawValue ?? 0)), bodyCount, isInline ? 1 : 0, count, outputCount, inputAncestry.count,
        ]
        var input: [UInt64] = []
        input.reserveCapacity(scalarValues.count + inputAncestry.count)
        for value in scalarValues {
            guard let word = UInt64(exactly: value) else { return nil }
            input.append(word)
        }
        for active in inputAncestry {
            input.append(UInt64(UInt32(bitPattern: active.rawValue)))
        }
        return LeanInlineExpansionBudget.evaluate(input)
    }

    private func decodeInt(_ word: UInt64) -> Int? {
        Int(exactly: word)
    }

    func consumeWork(_ count: Int, arena: KIRArena) -> Bool {
        guard let result = leanOperation(.consumeWork, arena: arena, count: count),
           result.count == 2, result[0] <= 1,
           let updatedWork = decodeInt(result[1]) else {
            preconditionFailure("Invalid Lean inline budget result")
        }
        let accepted = result[0] == 1
        work = updatedWork
        return accepted
    }

    func enter(_ function: KIRFunction, arena: KIRArena, isInline: Bool = false) -> Bool {
        guard let result = leanOperation(
            .enter, arena: arena, symbol: function.symbol, bodyCount: function.body.count, isInline: isInline
        ), result.count == 3, result[0] <= 1,
           let updatedWork = decodeInt(result[1]),
           let updatedNesting = decodeInt(result[2]) else {
            preconditionFailure("Invalid Lean inline budget result")
        }
        work = updatedWork
        guard result[0] == 1 else { return false }
        ancestry.append(function.symbol)
        if isInline { inlineSymbols.insert(function.symbol) }
        nesting = updatedNesting
        return true
    }

    func leave() {
        guard let result = leanOperation(.leave),
           result.count == 2, result[0] <= 1,
           let updatedNesting = decodeInt(result[1]) else {
            preconditionFailure("Invalid Lean inline budget result")
        }
        guard result[0] == 1 else { return }
        ancestry.removeLast()
        nesting = updatedNesting
    }

    func permitsOutput(_ count: Int, arena: KIRArena) -> Bool {
        guard let result = leanOperation(.permitsOutput, arena: arena, count: count),
           result.count == 1, result[0] <= 1 else {
            preconditionFailure("Invalid Lean inline budget result")
        }
        return result[0] == 1
    }

    func permitsAdditional(_ count: Int, outputCount: Int, arena: KIRArena) -> Bool {
        guard let result = leanOperation(
            .permitsAdditional, arena: arena, count: count, outputCount: outputCount
        ), result.count == 1, result[0] <= 1 else {
            preconditionFailure("Invalid Lean inline budget result")
        }
        return result[0] == 1
    }
}
