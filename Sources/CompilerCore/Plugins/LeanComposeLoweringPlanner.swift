enum LeanComposeLoweringPlanner {
    enum Instruction {
        case other
        case beginBlock
        case direct(composable: Bool, currentComposer: Bool, hasResult: Bool)
        case virtual(composable: Bool)

        // Tags 8–15 encode direct-call flags in bits 0–2; tags 16–17 encode virtual calls.
        var word: UInt64 {
            switch self {
            case .other: 0
            case .beginBlock: 1
            case let .direct(composable, currentComposer, hasResult):
                8 | (composable ? 1 : 0) | (currentComposer ? 2 : 0) | (hasResult ? 4 : 0)
            case let .virtual(composable): composable ? 17 : 16
            }
        }
    }

    enum ComposerSource: UInt8 {
        case injected = 1
        case explicit = 2
        case null = 3
    }

    enum Rewrite: UInt64 {
        case keep = 0
        case appendArguments = 1
        case copyComposer = 2
        case drop = 3
    }

    struct Plan {
        let preambleIndex: Int
        let composer: ComposerSource
        let rewrites: [Rewrite]
    }

    static func plan(instructions: [UInt64], hasInjected: Bool, hasExplicit: Bool) -> Plan? {
        guard let result = LeanParser.runScan(ComposeLoweringPlanInput(
            instructions: instructions,
            hasInjected: hasInjected,
            hasExplicit: hasExplicit
        )) else {
            preconditionFailure("Lean Compose lowering planner did not return a result")
        }
        if result.composer == 0 {
            precondition(result.preambleIndex == 0 && result.rewrites.isEmpty)
            return nil
        }
        guard let composer = ComposerSource(rawValue: result.composer),
              result.preambleIndex <= UInt64(instructions.count),
              result.rewrites.count == instructions.count
        else {
            preconditionFailure("Invalid Lean Compose lowering plan")
        }
        let rewrites = result.rewrites.map { word in
            guard let rewrite = Rewrite(rawValue: word) else {
                preconditionFailure("Invalid Lean Compose lowering rewrite")
            }
            return rewrite
        }
        return Plan(preambleIndex: Int(result.preambleIndex), composer: composer, rewrites: rewrites)
    }
}
