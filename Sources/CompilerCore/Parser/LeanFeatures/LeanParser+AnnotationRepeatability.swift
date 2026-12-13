extension LeanParser {
    private static let annotationRepeatability = AnnotationRepeatabilityScalar(resolve: resolveFeatureSymbol)

    static func rejectDuplicateAnnotation(hasRepeatable: Bool, hasJvmRepeatable: Bool) -> Bool {
        let result = requireLeanResult(annotationRepeatability?.call(AnnotationRepeatabilityInput(
            hasRepeatable: hasRepeatable ? 1 : 0,
            hasJvmRepeatable: hasJvmRepeatable ? 1 : 0
        )))
        return result.reject != 0
    }
}
