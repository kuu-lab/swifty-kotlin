enum LeanKlibFinallyPlanner {
    struct Step {
        let stackIndex: Int
        let skipping: Int
        let outerHandlerIndex: Int?
    }

    static func plan(handlerDepths: [Int], destinationDepth: Int) -> [Step] {
        let request = KlibFinallyCleanupInput(
            handlerDepths: handlerDepths.map(UInt64.init),
            destinationDepth: UInt64(destinationDepth)
        )
        let words = requireLeanResult(LeanParser.runScan(
            request, capacityBoost: handlerDepths.count * 2
        )).steps
        precondition(words.count.isMultiple(of: 3))
        return stride(from: 0, to: words.count, by: 3).map { offset in
            let handler = words[offset + 2]
            return Step(
                stackIndex: Int(words[offset]),
                skipping: Int(words[offset + 1]),
                outerHandlerIndex: handler == .max ? nil : Int(handler)
            )
        }
    }
}
