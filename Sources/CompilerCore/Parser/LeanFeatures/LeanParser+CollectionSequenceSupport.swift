import Foundation

extension LeanParser {
    enum CollectionFallbackElement {
        case element(TypeID)
        case entry(key: TypeID, value: TypeID)
    }

    private typealias ComputeCollectionFallbackElement = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let collectionFallbackElementEntry = featureSymbol(
        "kswiftk_lean_parser_collection_fallback_element", as: ComputeCollectionFallbackElement.self
    )

    static func collectionFallbackElement(_ words: [UInt64]) -> CollectionFallbackElement {
        guard let entry = collectionFallbackElementEntry else {
            preconditionFailure("Lean collection fallback element binding is unavailable")
        }
        var result: [UInt64] = [0, 0]
        let count = words.withUnsafeBufferPointer { input in
            result.withUnsafeMutableBufferPointer { output in
                entry(input.baseAddress!, input.count, output.baseAddress!, output.count)
            }
        }
        guard let first = UInt32(exactly: result[0]) else {
            preconditionFailure("Lean collection fallback returned an invalid TypeID")
        }
        let type = TypeID(rawValue: Int32(bitPattern: first))
        switch count {
        case 1:
            return .element(type)
        case 2:
            guard let second = UInt32(exactly: result[1]) else {
                preconditionFailure("Lean collection fallback returned an invalid Map.Entry value TypeID")
            }
            return .entry(key: type, value: TypeID(rawValue: Int32(bitPattern: second)))
        default:
            preconditionFailure("Lean collection fallback element binding failed")
        }
    }
}

extension LeanParser {
    private typealias CollectionLiteralOfInvalidSite = @convention(c) (UInt8) -> UInt8

    private static let collectionLiteralOfInvalidSiteEntry = featureSymbol(
        "kswiftk_lean_parser_collection_literal_of_invalid_site", as: CollectionLiteralOfInvalidSite.self
    )

    private static let collectionLiteralOfTargetsEntry = featureSymbol(
        "kswiftk_lean_parser_collection_literal_of_targets", as: WordPlan.self
    )

    static func collectionLiteralOfInvalidSite(isCompanionMember: Bool) -> Bool {
        guard let entry = collectionLiteralOfInvalidSiteEntry else {
            preconditionFailure("Missing Lean collection literal 'of' declaration check")
        }
        switch entry(isCompanionMember ? 1 : 0) {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean collection literal 'of' declaration check failed")
        }
    }

    static func collectionLiteralOfDiagnosticTargets(_ members: [FunDecl], interner: StringInterner) -> [Int] {
        guard !members.isEmpty else { return [] }
        guard let entry = collectionLiteralOfTargetsEntry else {
            preconditionFailure("Missing Lean collection literal 'of' overload check")
        }

        let input: [UInt64] = members.map { member in
            let hasOfName: UInt64 = interner.resolve(member.name) == "of" ? 1 : 0
            let hasOperator: UInt64 = member.modifiers.contains(.operator) ? 2 : 0
            let hasVararg: UInt64 = member.valueParams.contains(where: \.isVararg) ? 4 : 0
            return hasOfName | hasOperator | hasVararg
        }
        var output = [UInt64](repeating: 0, count: members.count)
        let written = input.withUnsafeBufferPointer { source in
            output.withUnsafeMutableBufferPointer { target in
                entry(source.baseAddress!, source.count, target.baseAddress!, target.count)
            }
        }
        precondition(written <= UInt64(members.count), "Lean collection literal 'of' overload check failed")
        return output.prefix(Int(written)).map { index in
            precondition(index < UInt64(members.count), "Invalid Lean collection literal 'of' diagnostic target")
            return Int(index)
        }
    }
}

enum LeanIterableElementDefaultLambdaShape: UInt8 {
    case none = 0
    case intToElement = 1
}

enum LeanIterableElementSourceBindPolicy: UInt8 {
    case none = 0
    case listThenIterable = 1
}

struct LeanIterableElementPlan: Equatable {
    let applies: Bool
    let arityAccepted: Bool
    let expectedArgumentCount: Int
    let defaultLambdaShape: LeanIterableElementDefaultLambdaShape
    let nullableElementResult: Bool
    let wrapResultForSafeCall: Bool
    let sourceBindPolicy: LeanIterableElementSourceBindPolicy
    let unmarkHOFArgumentsAfterBind: Bool
}

extension LeanParser {
    /// Lean owns the callee spelling, receiver eligibility, arity, callback
    /// shape, nullability, and source-binding policy. Swift materializes the
    /// referenced types and performs every inference or binding side effect.
    static func iterableElementPlan(
        calleeName: String,
        isSequenceReceiver: Bool,
        isCollectionReceiver: Bool,
        isIterableReceiver: Bool,
        argumentCount: Int,
        safeCall: Bool
    ) -> LeanIterableElementPlan? {
        guard argumentCount >= 0, let result = runScan(IterableElementPlanInput(
            calleeName: [UInt8](calleeName.utf8),
            isSequenceReceiver: isSequenceReceiver,
            isCollectionReceiver: isCollectionReceiver,
            isIterableReceiver: isIterableReceiver,
            argumentCount: UInt64(argumentCount),
            safeCall: safeCall
        )), result.expectedArgumentCount <= UInt64(Int.max),
              let defaultLambdaShape = LeanIterableElementDefaultLambdaShape(rawValue: result.defaultLambdaShape),
              let sourceBindPolicy = LeanIterableElementSourceBindPolicy(rawValue: result.sourceBindPolicy)
        else {
            return nil
        }
        return LeanIterableElementPlan(
            applies: result.applies,
            arityAccepted: result.arityAccepted,
            expectedArgumentCount: Int(result.expectedArgumentCount),
            defaultLambdaShape: defaultLambdaShape,
            nullableElementResult: result.nullableElementResult,
            wrapResultForSafeCall: result.wrapResultForSafeCall,
            sourceBindPolicy: sourceBindPolicy,
            unmarkHOFArgumentsAfterBind: result.unmarkHOFArgumentsAfterBind
        )
    }
}

extension LeanParser {
    private static let sequenceBuilderExtensionElementTypesEntry = featureSymbol(
        "kswiftk_lean_parser_sequence_builder_extension_element_types",
        as: SequenceBuilderExtensionElementTypes.self
    )

    private typealias SequenceBuilderExtensionElementTypes = @convention(c) (
        UInt64,
        UnsafePointer<UInt64>?,
        Int,
        UnsafeMutablePointer<UInt64>?,
        Int
    ) -> Int

    static func sequenceBuilderExtensionElementTypes(
        builderReceiver: SymbolID,
        events: [UInt64]
    ) -> [TypeID]? {
        guard let entry = sequenceBuilderExtensionElementTypesEntry else { return nil }
        var output = [UInt64](repeating: 0, count: events.count)
        let written = events.withUnsafeBufferPointer { input in
            output.withUnsafeMutableBufferPointer { destination in
                entry(
                    UInt64(UInt32(bitPattern: builderReceiver.rawValue)),
                    input.baseAddress,
                    input.count,
                    destination.baseAddress,
                    destination.count
                )
            }
        }
        guard written >= 0, written <= output.count else { return nil }
        return output.prefix(written).map {
            TypeID(rawValue: Int32(bitPattern: UInt32(truncatingIfNeeded: $0)))
        }
    }
}

extension LeanParser {
    private static let sequenceFlatMapPlanScalarBinding: SequenceFlatMapPlanScalar? = {
        SequenceFlatMapPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequenceFlatMapPlan(
        operation: UInt8,
        callbackForm: UInt8,
        receiverIsSequence: Bool,
        receiverIsArray: Bool,
        isSequenceStdlibFunction: Bool
    ) -> SequenceFlatMapPlanResult? {
        sequenceFlatMapPlanScalarBinding?.call(
            SequenceFlatMapPlanInput(
                operation: operation,
                callbackForm: callbackForm,
                receiverIsSequence: receiverIsSequence,
                receiverIsArray: receiverIsArray,
                isSequenceStdlibFunction: isSequenceStdlibFunction
            )
        )
    }
}

extension LeanParser {
    private static let sequencePlusMinusRewriteScalarBinding: SequencePlusMinusPlanScalar? = {
        SequencePlusMinusPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequencePlusMinusRewriteDecision(
        operation: LeanBindings.SequencePlusMinusOperation,
        receiverIsTracked: Bool,
        argument: LeanBindings.SequencePlusMinusArgument,
        hasResult: Bool
    ) -> SequencePlusMinusPlanResult? {
        sequencePlusMinusRewriteScalarBinding?.call(
            SequencePlusMinusPlanInput(
                operation: operation,
                receiverIsTracked: receiverIsTracked,
                argument: argument,
                hasResult: hasResult
            )
        )
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let sequenceProvenanceResolutionScalarBinding: SequenceProvenanceResolutionScalar? = {
        SequenceProvenanceResolutionScalar(resolve: resolveFeatureSymbol)
    }()

    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let sequenceRepresentationDecisionScalarBinding: SequenceRepresentationDecisionScalar? = {
        SequenceRepresentationDecisionScalar(resolve: resolveFeatureSymbol)
    }()

    /// Clear a contradictory `RuntimeSequenceBox` / source-object provenance
    /// pair from a raw `ClassificationFacts` mask, mirroring
    /// `ParserProofs.SequenceProvenanceFacts.resolveProvenance`. Masks without
    /// the clashing pair are returned unchanged.
    static func resolveSequenceProvenanceFacts(_ facts: UInt32) -> UInt32? {
        sequenceProvenanceResolutionScalarBinding?.call(
            SequenceProvenanceResolutionInput(facts: facts)
        )?.resolvedFacts
    }

    /// The runtime representation a raw `ClassificationFacts` mask commits
    /// to, mirroring `ParserProofs.SequenceProvenanceFacts.representation`.
    /// The ABI tags are runtimeBox 0, sourceObject 1, notSequence 2, unknown 3.
    static func sequenceRepresentationDecision(
        of facts: UInt32
    ) -> CollectionLiteralLoweringSupport.SequenceRuntimeRepresentation? {
        guard let tag = sequenceRepresentationDecisionScalarBinding?.call(
            SequenceRepresentationDecisionInput(facts: facts)
        )?.representation else { return nil }
        switch tag {
        case 0: return .runtimeBox
        case 1: return .sourceObject
        case 2: return .notSequence
        case 3: return .unknown
        default: return nil
        }
    }
}

extension LeanParser {
    static func sequenceTerminalPlan(
        names: [UInt8],
        hasResolvedSymbol: Bool,
        isFunctionSymbol: Bool,
        sourceBackedSymbol: Bool,
        hasReceiver: Bool,
        receiverKind: UInt64,
        argumentCount: Int
    ) -> [UInt64]? {
        runScan(SequenceTerminalPlanInput(
            names: names,
            hasResolvedSymbol: hasResolvedSymbol ? 1 : 0,
            isFunctionSymbol: isFunctionSymbol ? 1 : 0,
            sourceBackedSymbol: sourceBackedSymbol ? 1 : 0,
            hasReceiver: hasReceiver ? 1 : 0,
            receiverKind: receiverKind,
            argumentCount: UInt64(argumentCount)
        ))?.words
    }
}

extension LeanParser {
    private typealias SourceBackedFlatMapOverloadPlan = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static let sourceBackedFlatMapOverloadEntry = featureSymbol(
        "kswiftk_lean_parser_source_backed_flat_map_overload",
        as: SourceBackedFlatMapOverloadPlan.self
    )

    static func sourceBackedFlatMapOverload(_ input: [UInt64]) -> UInt64? {
        guard let entry = sourceBackedFlatMapOverloadEntry, input.count >= 3 else { return nil }
        var output = [UInt64.max]
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count == 1 else { return nil }
        return output[0]
    }
}

extension LeanParser {
    private static let toCollectionRewritePlanScalarBinding: ToCollectionRewritePlanScalar? = {
        ToCollectionRewritePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func toCollectionRewritePlan(_ input: ToCollectionRewritePlanInput) -> ToCollectionRewritePlanResult? {
        toCollectionRewritePlanScalarBinding?.call(input)
    }
}
