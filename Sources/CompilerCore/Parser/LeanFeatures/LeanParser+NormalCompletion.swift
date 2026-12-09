extension LeanParser {
    enum CompletionShape: UInt8 {
        case leaf = 0
        case returnExpr = 1
        case primary = 2
        case pair = 3
        case ifExpr = 4
        case whenExpr = 5
        case tryExpr = 6
        case block = 7
        case indexed = 8
        case call = 9
    }

    enum CompletionQuery: UInt8 {
        case isNothing = 0
        case returnsThroughLambda = 1
        case hasLambdaReturnTarget = 2
        case primary = 3
        case secondary = 4
        case tail = 5
        case alternative = 6
        case isExhaustive = 7
        case finallyBody = 8
        case directBlockReturn = 9
        case containsBlockReturn = 10
        case guardedReceiver = 11
        case hasInlineSignature = 12
        case inlineBodyCompletes = 13
    }

    private typealias CompletionOracle = (CompletionQuery, Int) -> Bool
    private typealias CompletionCallback = @convention(c) (UnsafeRawPointer, UInt8, Int) -> UInt8
    private typealias CompletionEntry = @convention(c) (
        UnsafeRawPointer, CompletionCallback, UInt8, UInt8, Int
    ) -> UInt64

    private static let completionEntry = featureSymbol(
        "kswiftk_lean_parser_normal_completion", as: CompletionEntry.self
    )

    static func normalCompletion(
        _ shape: CompletionShape, inlined: Bool = false, count: Int = 0,
        ask: (CompletionQuery, Int) -> Bool
    ) -> Bool {
        guard let completionEntry else {
            preconditionFailure("Lean normal completion is unavailable")
        }
        // The bridge calls the oracle synchronously and never retains its address.
        let result = withoutActuallyEscaping(ask) { oracle in
            withUnsafePointer(to: oracle) { pointer in
                completionEntry(pointer, { context, tag, index in
                    guard let query = CompletionQuery(rawValue: tag) else {
                        preconditionFailure("Unknown normal completion query")
                    }
                    let ask = context.assumingMemoryBound(to: CompletionOracle.self).pointee
                    return ask(query, index) ? 1 : 0
                }, shape.rawValue, inlined ? 1 : 0, count)
            }
        }
        switch result {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Invalid Lean normal completion result")
        }
    }
}
