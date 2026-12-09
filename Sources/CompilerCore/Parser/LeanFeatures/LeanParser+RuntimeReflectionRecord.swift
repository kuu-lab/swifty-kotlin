struct RuntimeReflectionRecordPolicy: Sendable {
    enum RecordInputs: UInt64 {
        case none, nominal, function, constructor
    }

    enum SignatureLookup: UInt64 {
        case materialize, knownOnly
    }

    enum AritySource: UInt64 {
        case zero, signature, index
    }

    struct CallableProjection {
        let aritySource: AritySource
        let isSuspend: Bool
        let isInline: Bool
    }

    private let inputs: [RecordInputs]
    private let signatureLookups: [SignatureLookup]
    private let projections: [CallableProjection]

    fileprivate init(words: [UInt64], kindCount: Int) {
        let lookupCount = 2
        let projectionCount = 32
        precondition(words.count == kindCount + lookupCount + projectionCount)
        inputs = words.prefix(kindCount).map { RecordInputs(rawValue: $0)! }
        signatureLookups = words.dropFirst(kindCount).prefix(lookupCount).map { SignatureLookup(rawValue: $0)! }
        projections = words.suffix(projectionCount).map { word in
            CallableProjection(
                aritySource: AritySource(rawValue: word & 3)!,
                isSuspend: word & 4 != 0,
                isInline: word & 8 != 0
            )
        }
    }

    func recordInputs(for kind: SymbolKind) -> RecordInputs {
        inputs[Int(LeanParser.symbolKindTransportOrdinal(kind))]
    }

    func signatureLookup(hasIndex: Bool) -> SignatureLookup {
        signatureLookups[hasIndex ? 1 : 0]
    }

    func callableProjection(
        hasIndex: Bool,
        hasSignature: Bool,
        signatureSuspend: Bool,
        symbolSuspend: Bool,
        inlineSymbol: Bool
    ) -> CallableProjection {
        let row = (hasIndex ? 1 : 0)
            | (hasSignature ? 2 : 0)
            | (signatureSuspend ? 4 : 0)
            | (symbolSuspend ? 8 : 0)
            | (inlineSymbol ? 16 : 0)
        return projections[row]
    }
}

extension LeanParser {
    // The finite policy table avoids crossing the Lean bridge for every reflected symbol.
    static let runtimeReflectionRecordPolicy: RuntimeReflectionRecordPolicy = {
        let kindCount = Int(symbolKindTransportOrdinal(.label)) + 1
        guard let result = runScan(RuntimeReflectionRecordInput(kindCount: UInt64(kindCount))) else {
            preconditionFailure("Failed to load Lean runtime reflection record policy")
        }
        return RuntimeReflectionRecordPolicy(words: result.words, kindCount: kindCount)
    }()
}
