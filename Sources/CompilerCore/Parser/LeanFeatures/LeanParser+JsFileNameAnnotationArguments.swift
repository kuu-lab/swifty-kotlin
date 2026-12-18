extension LeanParser {
    typealias JsFileNameAnnotationKind = LeanBindings.JsFileNameAnnotationArguments.AnnotationKind
    typealias JsFileNameArgumentEvidence = LeanBindings.JsFileNameAnnotationArguments.ArgumentEvidence
    typealias JsFileNameArgumentDecision = LeanBindings.JsFileNameAnnotationArguments.Decision

    static func jsFileNameArgumentDecision(
        kind: JsFileNameAnnotationKind,
        argumentCount: Int,
        evidence: JsFileNameArgumentEvidence
    ) -> JsFileNameArgumentDecision {
        let result = runWordBatch([JsFileNameAnnotationArgumentsInput(
            kind: kind,
            argumentCount: UInt64(argumentCount),
            evidence: evidence
        )])?.first
        return requireLeanResult(result?.decision)
    }
}
