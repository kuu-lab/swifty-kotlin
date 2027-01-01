package enum LeanComposeLoweringPlanner {
    package enum Instruction {
        case other
        case beginBlock
        case direct(composable: Bool, currentComposer: Bool, hasResult: Bool)
        case virtual(composable: Bool)

        // Tags 8–15 encode direct-call flags in bits 0–2; tags 16–17 encode virtual calls.
        fileprivate var word: UInt64 {
            switch self {
            case .other: 0
            case .beginBlock: 1
            case let .direct(composable, currentComposer, hasResult):
                8 | (composable ? 1 : 0) | (currentComposer ? 2 : 0) | (hasResult ? 4 : 0)
            case let .virtual(composable): composable ? 17 : 16
            }
        }
    }

    package enum ComposerSource: CaseIterable, Hashable, Sendable {
        case injected, explicit, null

        fileprivate init(_ source: LeanBindings.ComposeLoweringPlan.ComposerSource) {
            switch source {
            case .injected: self = .injected
            case .explicit: self = .explicit
            case .null: self = .null
            }
        }
    }

    package enum Rewrite: Hashable {
        case keep, appendArguments, copyComposer, drop

        fileprivate init?(rawValue: UInt64) {
            switch rawValue {
            case 0: self = .keep
            case 1: self = .appendArguments
            case 2: self = .copyComposer
            case 3: self = .drop
            default: return nil
            }
        }
    }

    package struct Plan {
        package let preambleIndex: Int
        package let composer: ComposerSource
        package let rewrites: [Rewrite]
    }

    package static func plan<Instructions: Collection>(
        instructions: Instructions, hasInjected: Bool, hasExplicit: Bool
    ) -> Plan? where Instructions.Element == Instruction {
        let words = instructions.map(\.word)
        guard let result = LeanParser.runScan(ComposeLoweringPlanInput(
            instructions: words,
            hasInjected: hasInjected,
            hasExplicit: hasExplicit
        )) else {
            preconditionFailure("Lean Compose lowering planner did not return a result")
        }
        guard let composer = result.composer else {
            precondition(result.preambleIndex == 0 && result.rewrites.isEmpty)
            return nil
        }
        guard result.preambleIndex <= UInt64(words.count),
              result.rewrites.count == words.count
        else {
            preconditionFailure("Invalid Lean Compose lowering plan")
        }
        let rewrites = result.rewrites.map { word in
            guard let rewrite = Rewrite(rawValue: word) else {
                preconditionFailure("Invalid Lean Compose lowering rewrite")
            }
            return rewrite
        }
        return Plan(preambleIndex: Int(result.preambleIndex), composer: ComposerSource(composer), rewrites: rewrites)
    }
}
