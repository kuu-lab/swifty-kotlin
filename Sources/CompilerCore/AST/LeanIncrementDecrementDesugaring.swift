enum LeanIncrementDecrementDesugaring {
    typealias Target = LeanBindings.IncrementDecrementDesugaring.Target

    enum Component: UInt64 {
        case name = 0
        case thisReference = 1
        case integerLiteral = 2
        case expression = 3
    }

    typealias EvaluationOrder = LeanBindings.IncrementDecrementDesugaring.EvaluationOrder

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
            target: target,
            isPrefix: isPrefix
        )
        let componentCount = target == .member ? 1 : components.count
        guard let result = LeanParser.runScan(input),
              result.captures.count == componentCount,
              result.captures.allSatisfy({ $0 <= 1 })
        else {
            LeanParser.reportUnavailable(diagnostics, at: range)
            return nil
        }
        return Plan(order: result.order, captures: result.captures.map { $0 == 1 })
    }
}
