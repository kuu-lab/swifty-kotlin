enum LeanCollectionMemberRewritePlanner {
    enum Operation: UInt64 {
        case size = 0
        case count = 1
        case isEmpty = 2
    }

    enum Target: UInt64 {
        case sourceFallback = 0
        case listSize = 1
        case mapSize = 2
        case setSize = 3
        case arraySize = 4
        case rangeCount = 5
        case listIsEmpty = 6
        case setIsEmpty = 7
        case mapIsEmpty = 8
        case rangeIsEmpty = 9
    }

    struct TrackedFacts {
        let list: Bool
        let map: Bool
        let set: Bool
        let array: Bool
        let range: Bool
        let ulongRange: Bool
    }

    struct Plan {
        let target: Target
        let preserveThrownResult: Bool
    }

    static func plan(
        operation: Operation,
        argumentCount: Int,
        facts: TrackedFacts
    ) -> Plan {
        guard let transport = LeanParser.wordTransport else {
            preconditionFailure("Lean collection member rewrite planner is unavailable")
        }

        let input = CollectionMemberRewriteInput(
            operation: operation.rawValue,
            argumentCount: UInt64(argumentCount),
            list: facts.list,
            map: facts.map,
            set: facts.set,
            array: facts.array,
            range: facts.range,
            ulongRange: facts.ulongRange
        )
        let output: CollectionMemberRewriteResult
        do {
            output = try transport.call(input)
        } catch {
            preconditionFailure("Lean collection member rewrite planner rejected its input: \(error)")
        }
        guard let target = Target(rawValue: output.target) else {
            preconditionFailure("Invalid Lean collection member rewrite target: \(output.target)")
        }
        guard target != .sourceFallback || !output.preserveThrownResult else {
            preconditionFailure("Source fallback cannot preserve a rewritten thrown-result channel")
        }
        return Plan(target: target, preserveThrownResult: output.preserveThrownResult)
    }
}
