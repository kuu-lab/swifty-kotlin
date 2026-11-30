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
            Int(symbol?.rawValue ?? 0), bodyCount, isInline ? 1 : 0, count, outputCount, inputAncestry.count,
        ]
        var input: [UInt64] = []
        input.reserveCapacity(scalarValues.count + inputAncestry.count)
        for value in scalarValues {
            guard let word = UInt64(exactly: value) else { return nil }
            input.append(word)
        }
        for active in inputAncestry {
            guard active.rawValue >= 0 else { return nil }
            input.append(UInt64(active.rawValue))
        }
        return LeanInlineExpansionBudget.evaluate(input)
    }

    private func decodeInt(_ word: UInt64) -> Int? {
        Int(exactly: word)
    }

    func consumeWork(_ count: Int, arena: KIRArena) -> Bool {
        if let result = leanOperation(.consumeWork, arena: arena, count: count),
           result.count == 2, result[0] <= 1,
           let updatedWork = decodeInt(result[1]) {
            let accepted = result[0] == 1
            work = updatedWork
            return accepted
        }
        guard count <= limits.work - work,
              arena.expressions.count - initialExpressionCount <= limits.expressions
        else { return false }
        work += count
        return true
    }

    func enter(_ function: KIRFunction, arena: KIRArena, isInline: Bool = false) -> Bool {
        if let result = leanOperation(
            .enter, arena: arena, symbol: function.symbol, bodyCount: function.body.count, isInline: isInline
        ), result.count == 3, result[0] <= 1,
           let updatedWork = decodeInt(result[1]),
           let updatedNesting = decodeInt(result[2]) {
            work = updatedWork
            guard result[0] == 1 else { return false }
            ancestry.append(function.symbol)
            if isInline { inlineSymbols.insert(function.symbol) }
            nesting = updatedNesting
            return true
        }
        guard consumeWork(ancestry.count, arena: arena),
              !ancestry.contains(function.symbol), nesting < limits.nesting,
              function.body.count <= limits.instructions,
              consumeWork(max(1, function.body.count), arena: arena)
        else { return false }
        ancestry.append(function.symbol)
        if isInline { inlineSymbols.insert(function.symbol) }
        nesting += 1
        return true
    }

    func leave() {
        if let result = leanOperation(.leave),
           result.count == 2, result[0] <= 1,
           let updatedNesting = decodeInt(result[1]) {
            if result[0] == 1 {
                ancestry.removeLast()
                nesting = updatedNesting
                return
            }
        }
        ancestry.removeLast()
        nesting -= 1
    }

    func permitsOutput(_ count: Int, arena: KIRArena) -> Bool {
        if let result = leanOperation(.permitsOutput, arena: arena, count: count),
           result.count == 1, result[0] <= 1 {
            return result[0] == 1
        }
        return count <= limits.instructions
            && arena.expressions.count - initialExpressionCount <= limits.expressions
    }

    func permitsAdditional(_ count: Int, outputCount: Int, arena: KIRArena) -> Bool {
        if let result = leanOperation(
            .permitsAdditional, arena: arena, count: count, outputCount: outputCount
        ), result.count == 1, result[0] <= 1 {
            return result[0] == 1
        }
        return count <= limits.instructions - outputCount
            && count <= limits.expressions - (arena.expressions.count - initialExpressionCount)
    }
}
