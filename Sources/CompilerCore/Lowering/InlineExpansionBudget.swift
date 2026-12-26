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
        let expressionDelta = arena.map { $0.expressions.count - initialExpressionCount } ?? 0
        let symbolBits = Int(UInt32(bitPattern: symbol?.rawValue ?? 0))
        // Preserve the original exact conversions before entering Lean. The
        // fixed header occupies 14 words; fill it directly instead of
        // allocating an intermediate [Int] on every instruction budget check.
        guard let workLimit = UInt64(exactly: limits.work),
              let instructionLimit = UInt64(exactly: limits.instructions),
              let expressionLimit = UInt64(exactly: limits.expressions),
              let nestingLimit = UInt64(exactly: limits.nesting),
              let currentWork = UInt64(exactly: work),
              let currentNesting = UInt64(exactly: nesting),
              let delta = UInt64(exactly: expressionDelta),
              let symbolWord = UInt64(exactly: symbolBits),
              let bodyWords = UInt64(exactly: bodyCount),
              let countWord = UInt64(exactly: count),
              let outputWord = UInt64(exactly: outputCount)
        else { return nil }
        var input = [UInt64](repeating: 0, count: 14 + inputAncestry.count)
        input[0] = operation.rawValue
        input[1] = workLimit
        input[2] = instructionLimit
        input[3] = expressionLimit
        input[4] = nestingLimit
        input[5] = currentWork
        input[6] = currentNesting
        input[7] = delta
        input[8] = symbolWord
        input[9] = bodyWords
        input[10] = isInline ? 1 : 0
        input[11] = countWord
        input[12] = outputWord
        input[13] = UInt64(inputAncestry.count)
        for (offset, active) in inputAncestry.enumerated() {
            input[14 + offset] = UInt64(UInt32(bitPattern: active.rawValue))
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
