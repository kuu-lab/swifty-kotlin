enum LeanIncrementDecrementDesugaring {
    enum Target: UInt8 {
        case name = 0
        case member = 1
        case indexed = 2
    }

    enum Component: UInt64 {
        case name = 0
        case thisReference = 1
        case integerLiteral = 2
        case expression = 3
    }

    enum EvaluationOrder: UInt8 {
        case saveThenAssign = 0
        case assignThenSave = 1
        case assignThenRead = 2
    }

    struct Plan {
        let order: EvaluationOrder
        let captures: [Bool]
    }

    static func plan(
        target: Target,
        isPrefix: Bool,
        components: [Component] = [],
        diagnostics: DiagnosticEngine?,
        range: SourceRange
    ) -> Plan? {
        let input = IncrementDecrementDesugaringInput(
            components: components.map(\.rawValue),
            target: target.rawValue,
            isPrefix: isPrefix
        )
        let componentCount = target == .member ? 1 : components.count
        guard let result = LeanParser.runScan(input),
              let order = EvaluationOrder(rawValue: result.order),
              result.captures.count == componentCount,
              result.captures.allSatisfy({ $0 <= 1 })
        else {
            LeanParser.reportUnavailable(diagnostics, at: range)
            return nil
        }
        return Plan(order: order, captures: result.captures.map { $0 == 1 })
    }
}
