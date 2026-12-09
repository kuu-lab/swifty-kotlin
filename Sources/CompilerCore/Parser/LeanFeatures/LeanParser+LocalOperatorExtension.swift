extension LeanParser {
    enum LocalOperatorExtensionFact: Int {
        case hasLocalBinding = 0
        case hasSymbol
        case isFunction
        case isLocalFunction
        case isOperatorFunction
        case hasSignature
        case hasDeclaredReceiver
        case declaresExtensionReceiver
        case isHidden
        case isAccessible
        case isReplacedExpect
        case receiverMatches
        case isViable
    }

    private typealias LocalOperatorExtensionQuery = @convention(c) (UnsafeRawPointer, Int, Int) -> UInt8
    private typealias LocalOperatorExtensionEntry = @convention(c) (
        UInt8, UInt8, Int, UnsafeRawPointer, LocalOperatorExtensionQuery,
        UnsafeMutablePointer<UInt64>?, Int
    ) -> UInt64

    private static let localOperatorExtensionEntry = featureSymbol(
        "kswiftk_lean_parser_local_operator_extension", as: LocalOperatorExtensionEntry.self
    )

    static func localOperatorExtensionSelection(
        candidateCount: Int,
        receiverIsError: Bool,
        hasCall: Bool,
        query: (Int, LocalOperatorExtensionFact) -> Bool
    ) -> [Int]? {
        guard let entry = localOperatorExtensionEntry, candidateCount >= 0 else { return nil }
        var output = Array(repeating: UInt64.max, count: max(1, candidateCount))
        let count = withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { state in
                output.withUnsafeMutableBufferPointer { buffer in
                    entry(
                        receiverIsError ? 1 : 0,
                        hasCall ? 1 : 0,
                        candidateCount,
                        state,
                        { state, candidate, fact in
                            let query = state.assumingMemoryBound(
                                to: ((Int, LocalOperatorExtensionFact) -> Bool).self
                            ).pointee
                            guard let fact = LocalOperatorExtensionFact(rawValue: fact) else { return 0 }
                            return query(candidate, fact) ? 1 : 0
                        },
                        buffer.baseAddress,
                        buffer.count
                    )
                }
            }
        }
        guard count != UInt64.max, count <= UInt64(candidateCount) else { return nil }
        let positions = output[..<Int(count)].map(Int.init)
        guard positions.allSatisfy({ $0 >= 0 && $0 < candidateCount }) else { return nil }
        return positions
    }
}
