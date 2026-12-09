extension LeanParser {
    struct ConstructorParameterFacts {
        let selfSubstitution: Bool
        let capturedEnclosing: Bool
        let activeBuilderInference: Bool
        let lexical: Bool

        fileprivate var mask: UInt8 {
            (selfSubstitution ? 1 : 0) | (capturedEnclosing ? 2 : 0)
                | (activeBuilderInference ? 4 : 0) | (lexical ? 8 : 0)
        }
    }

    struct ConstructorInferenceEvidence {
        let expectedType: Bool
        let explicitType: Bool
        let argument: Bool

        fileprivate var mask: UInt8 {
            (expectedType ? 1 : 0) | (explicitType ? 2 : 0) | (argument ? 4 : 0)
        }
    }

    enum ConstructorInferenceDiagnostic {
        case none
        case parameter(Int)
        case unavailable
    }

    private struct ConstructorInferenceCallbacks {
        let facts: (Int) -> ConstructorParameterFacts
        let evidence: (Int) -> ConstructorInferenceEvidence
    }

    private typealias ReadConstructorInference = @convention(c) (UnsafeRawPointer, Int, UInt8) -> UInt8
    private typealias FirstConstructorInferenceDiagnostic = @convention(c) (
        Int, UnsafeRawPointer, ReadConstructorInference
    ) -> UInt64

    private static let constructorInferenceEntry = featureSymbol(
        "kswiftk_lean_parser_constructor_inference_first_diagnostic", as: FirstConstructorInferenceDiagnostic.self
    )

    private static let readConstructorInference: ReadConstructorInference = { context, index, readEvidence in
        let callbacks = context.assumingMemoryBound(to: ConstructorInferenceCallbacks.self).pointee
        return readEvidence == 0 ? callbacks.facts(index).mask : callbacks.evidence(index).mask
    }

    static func firstConstructorInferenceDiagnostic(
        count: Int,
        facts: (Int) -> ConstructorParameterFacts,
        evidence: (Int) -> ConstructorInferenceEvidence
    ) -> ConstructorInferenceDiagnostic {
        guard count > 0 else { return .none }
        guard let select = constructorInferenceEntry else { return .unavailable }
        let result = withoutActuallyEscaping(facts) { facts in
            withoutActuallyEscaping(evidence) { evidence in
                let callbacks = ConstructorInferenceCallbacks(facts: facts, evidence: evidence)
                return withUnsafePointer(to: callbacks) { context in
                    select(count, context, readConstructorInference)
                }
            }
        }
        if result == 0 { return .none }
        guard result <= UInt64(count) else { return .unavailable }
        return .parameter(Int(result - 1))
    }
}
