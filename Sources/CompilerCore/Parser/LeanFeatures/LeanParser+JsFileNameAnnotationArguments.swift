extension LeanParser {
    enum JsFileNameAnnotationKind: UInt8 {
        case fileName = 0
        case experimentalMarker = 1
    }

    enum JsFileNameArgumentEvidence: UInt8 {
        case uninspected = 0
        case string = 1
        case nonStringConstant = 2
        case nonStringLiteral = 3
        case unresolved = 4
    }

    enum JsFileNameArgumentDecision: UInt8 {
        case accepted = 0
        case inspectArgument = 1
        case fileNameArity = 2
        case markerArity = 3
        case typeMismatch = 4
        case notConstant = 5
    }

    static func jsFileNameArgumentDecision(
        kind: JsFileNameAnnotationKind,
        argumentCount: Int,
        evidence: JsFileNameArgumentEvidence
    ) -> JsFileNameArgumentDecision {
        let result = runWordBatch([JsFileNameAnnotationArgumentsInput(
            kind: kind.rawValue,
            argumentCount: UInt64(argumentCount),
            evidence: evidence.rawValue
        )])?.first
        return requireLeanResult(result.flatMap { JsFileNameArgumentDecision(rawValue: $0.decision) })
    }
}
