enum LeanAnnotationFactoryPhase: UInt8 {
    case record
    case typeCheck
    case runtimeFactory
}

enum LeanAnnotationFactoryDecision: UInt64 {
    case skip
    case metadata
    case dedicatedJSValidation
    case resolveConstruction
    case continueTypeChecking
    case createRuntimeFactory
}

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
                phase: phase.rawValue,
                factoryAlreadyExists: factoryAlreadyExists ? 1 : 0,
                annotationClassExists: annotationClassExists ? 1 : 0,
                constructionTokensExist: constructionTokensExist ? 1 : 0,
                availableConstructorExists: availableConstructorExists ? 1 : 0,
                typeCheckSucceeded: typeCheckSucceeded ? 1 : 0,
                runtimeRetention: runtimeRetention ? 1 : 0
              ), capacityBoost: 1),
              result.words.count == 1,
              let code = result.words.first,
              let decision = LeanAnnotationFactoryDecision(rawValue: code)
        else { return nil }
        return decision
    }
}
