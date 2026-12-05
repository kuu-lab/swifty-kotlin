extension LeanParser {
    static func objectSuperConstructor(
        argumentTypes: [TypeID?],
        candidateSignatures: [[TypeID?]?]
    ) -> Int? {
        // Zero represents an unknown argument or a type-parameter wildcard.
        // Each signature starts with its arity plus one, or zero if unavailable.
        func typeWord(_ type: TypeID?) -> UInt64 {
            type.map { UInt64(UInt32(bitPattern: $0.rawValue)) + 1 } ?? 0
        }

        var words = argumentTypes.map(typeWord)
        for signature in candidateSignatures {
            guard let signature else {
                words.append(0)
                continue
            }
            words.append(UInt64(signature.count) + 1)
            words.append(contentsOf: signature.lazy.map(typeWord))
        }
        let result = requireLeanResult(runScan(ObjectSuperConstructorInput(
            words: words,
            argumentCount: UInt64(argumentTypes.count)
        )))
        precondition(result.valid && result.candidatePlusOne <= UInt64(candidateSignatures.count))
        return result.candidatePlusOne == 0 ? nil : Int(result.candidatePlusOne - 1)
    }
}
