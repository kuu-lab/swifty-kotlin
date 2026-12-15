typealias LeanAnnotationFactoryPhase = LeanBindings.AnnotationFactoryStages.Phase
typealias LeanAnnotationFactoryDecision = LeanBindings.AnnotationFactoryStages.Decision

extension LeanParser {
    static func annotationFactoryStageDecision(
        phase: LeanAnnotationFactoryPhase,
        recordFQName: String,
        resolvedFQName: String = "",
        argumentCount: Int = 0,
        useSiteTarget: String? = nil,
        factoryAlreadyExists: Bool = false,
        annotationClassExists: Bool = false,
        constructionTokensExist: Bool = false,
        availableConstructorExists: Bool = false,
        typeCheckSucceeded: Bool = false,
        runtimeRetention: Bool = false
    ) -> LeanAnnotationFactoryDecision? {
        guard let count = UInt64(exactly: argumentCount),
              let result = runScan(AnnotationFactoryStagesInput(
                names: Array(recordFQName.utf8) + [0] + Array(resolvedFQName.utf8) + [0] + Array((useSiteTarget ?? "").utf8),
                argumentCount: count,
                phase: phase,
                factoryAlreadyExists: factoryAlreadyExists,
                annotationClassExists: annotationClassExists,
                constructionTokensExist: constructionTokensExist,
                availableConstructorExists: availableConstructorExists,
                typeCheckSucceeded: typeCheckSucceeded,
                runtimeRetention: runtimeRetention
              ))
        else { return nil }
        return result.decision
    }
}
