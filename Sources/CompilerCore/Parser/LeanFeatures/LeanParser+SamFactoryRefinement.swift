extension LeanParser {
    static func samFactoryAcceptsLambdaArity(lambdaParams: Int, functionParams: Int) -> Bool {
        let input = SamFactoryLambdaArityInput(
            lambdaParams: UInt64(lambdaParams),
            functionParams: UInt64(functionParams)
        )
        guard let result = runWordBatch([input])?.first else {
            fatalError("Lean SAM factory lambda arity check failed")
        }
        return result.accepts
    }

    static func samFactoryAllowsReturnTypeRefinement(
        _ candidates: [(shape: FunctionType?, annotated: Bool)]
    ) -> Bool {
        func encodeType(_ type: TypeID) -> UInt64 {
            UInt64(UInt32(bitPattern: type.rawValue))
        }

        // Each frame starts with its width. A zero width marks a missing
        // shape, and a zero receiver word represents an absent receiver.
        var words: [UInt64] = []
        for (shape, annotated) in candidates {
            guard let shape else {
                words.append(0)
                continue
            }
            words.append(UInt64(4 + shape.params.count + shape.contextReceivers.count))
            words.append(annotated ? 1 : 0)
            words.append(shape.isSuspend ? 1 : 0)
            words.append(shape.receiver.map { encodeType($0) + 1 } ?? 0)
            words.append(UInt64(shape.params.count))
            words.append(contentsOf: shape.params.map(encodeType))
            words.append(contentsOf: shape.contextReceivers.map(encodeType))
        }
        guard let result = runScan(SamFactoryRefinementInput(candidateWords: words)) else {
            fatalError("Lean SAM factory return type refinement failed")
        }
        return result.allowsRefinement
    }
}
