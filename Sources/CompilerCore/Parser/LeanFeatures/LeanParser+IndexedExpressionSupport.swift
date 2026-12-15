import Foundation

enum LeanIndexedAccessStage: UInt8 {
    case start = 0, afterExpression, afterComma, finish, done
}

enum LeanIndexedAccessAction: UInt8 {
    case invalid = 0, parseExpression, consumeComma, finish, accept, reject
}

extension LeanParser {
    static func indexedAccessStep(
        stage: LeanIndexedAccessStage,
        atClose: Bool,
        atComma: Bool,
        parseSucceeded: Bool,
        hasIndices: Bool,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> (LeanIndexedAccessAction, LeanIndexedAccessStage)? {
        guard let packed = runWordBatch([IndexedAccessControlInput(
            stage: stage.rawValue, atClose: atClose ? 1 : 0, atComma: atComma ? 1 : 0,
            parseSucceeded: parseSucceeded ? 1 : 0, hasIndices: hasIndices ? 1 : 0
        )])?.first?.packed else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let actionCode = packed % 256
        let stageCode = packed / 256
        guard packed != UInt64.max, stageCode <= UInt64(UInt8.max),
              let action = LeanIndexedAccessAction(rawValue: UInt8(actionCode)),
              let next = LeanIndexedAccessStage(rawValue: UInt8(stageCode))
        else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return (action, next)
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: the
    /// symbol is resolved once, and a missing symbol disables only this
    /// feature without affecting others.
    private static let uncheckedArrayViewLiteralScalarBinding: UncheckedArrayViewLiteralScalar? = {
        UncheckedArrayViewLiteralScalar(resolve: resolveFeatureSymbol)
    }()

    static func contextualIndexLiteralDecision(
        rows: [UInt64], parameterIndex: UInt64, isLiteral: Bool
    ) -> LeanBindings.IndexedLiteralExpectedType.PrimitiveKind?? {
        runScan(ContextualIndexLiteralInput(rows: rows, parameterIndex: parameterIndex, isLiteral: isLiteral))?.expected
    }

    static func uncheckedArrayViewLiteralDecision(
        valueIsLiteral: Bool,
        receiverIsUnsafeCast: Bool,
        castOperandHasType: Bool,
        sourceIsKotlinArray: Bool,
        sourcePrimitive: LeanBindings.IndexedLiteralExpectedType.PrimitiveKind?,
        viewIsKotlinArray: Bool,
        viewElementIsNonNullAny: Bool
    ) -> LeanBindings.IndexedLiteralExpectedType.PrimitiveKind?? {
        uncheckedArrayViewLiteralScalarBinding?.call(
            UncheckedArrayViewLiteralInput(
                valueIsLiteral: valueIsLiteral,
                receiverIsUnsafeCast: receiverIsUnsafeCast,
                castOperandHasType: castOperandHasType,
                sourceIsKotlinArray: sourceIsKotlinArray,
                sourcePrimitive: sourcePrimitive,
                viewIsKotlinArray: viewIsKotlinArray,
                viewElementIsNonNullAny: viewElementIsNonNullAny
            )
        )?.expected
    }
}

extension LeanParser {
    enum IndexedExtensionTier: Int {
        case local = 0, member, scoped, synthetic, bundled
    }

    enum IndexedExtensionMode: UInt8 {
        case tiers = 0, memberGroups, ordinaryCandidate, memberCandidate, syntheticCandidate
    }

    enum IndexedExtensionFact: Int {
        case isOperatorFunction = 0, hasMemberOwner, isSynthetic, isImported, hasPropertyParent
        case declaresReceiver, isHidden, isAccessible, isReplacedExpect, receiverMatches, isDslBlocked, isViable
    }

    private typealias IndexedExtensionQuery = @convention(c) (UnsafeRawPointer, Int) -> UInt8
    private typealias IndexedExtensionEntry = @convention(c) (
        UInt8, Int, UnsafeRawPointer, IndexedExtensionQuery
    ) -> UInt8

    private static let indexedExtensionEntry = featureSymbol(
        "kswiftk_lean_parser_indexed_operator_extension", as: IndexedExtensionEntry.self
    )

    static func indexedOperatorExtension(
        _ mode: IndexedExtensionMode,
        argument: Int = 0,
        diagnostics: DiagnosticEngine,
        range: SourceRange?,
        query: (Int) -> Bool
    ) -> Bool {
        guard let entry = indexedExtensionEntry else {
            reportUnavailable(diagnostics, at: range)
            return false
        }
        let result = withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { state in
                entry(mode.rawValue, argument, state) { state, index in
                    let query = state.assumingMemoryBound(to: ((Int) -> Bool).self).pointee
                    return query(index) ? 1 : 0
                }
            }
        }
        if result > 1 {
            reportUnavailable(diagnostics, at: range)
        }
        return result == 1
    }
}
