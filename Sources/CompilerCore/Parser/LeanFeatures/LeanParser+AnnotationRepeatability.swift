extension LeanParser {
    private static let annotationRepeatability = AnnotationRepeatabilityScalar(resolve: resolveFeatureSymbol)

    static func rejectDuplicateAnnotation(hasRepeatable: Bool, hasJvmRepeatable: Bool) -> Bool {
        requireLeanResult(annotationRepeatability?.call(AnnotationRepeatabilityInput(
            hasRepeatable: hasRepeatable,
            hasJvmRepeatable: hasJvmRepeatable
        ))).reject
    }
}
