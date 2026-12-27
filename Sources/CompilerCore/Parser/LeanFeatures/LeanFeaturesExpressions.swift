import Foundation

// MARK: - ExpressionDispatchSupport

extension LeanParser {
    typealias ComponentExtensionFacts = (isFunction: Bool, isOperator: Bool, receiverMatches: Bool)

    private typealias LoadComponentFallback = @convention(c) (UnsafeMutableRawPointer) -> Int
    private typealias ReadComponentCandidate = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias SelectComponentExtension = @convention(c) (
        UnsafeMutableRawPointer, Int, LoadComponentFallback, ReadComponentCandidate
    ) -> UInt64

    private static let componentExtensionEntry = featureSymbol(
        "kswiftk_lean_parser_select_component_extension", as: SelectComponentExtension.self
    )

    private struct ComponentExtensionInput {
        var candidates: [SymbolID]
        let fallback: () -> [SymbolID]
        let facts: (SymbolID) -> ComponentExtensionFacts
    }

    static func selectComponentOperatorExtension(
        scoped: [SymbolID],
        fallback: @escaping () -> [SymbolID],
        facts: @escaping (SymbolID) -> ComponentExtensionFacts
    ) -> SymbolID? {
        let select = requireLeanResult(componentExtensionEntry)
        var input = ComponentExtensionInput(candidates: scoped, fallback: fallback, facts: facts)
        let selected = withUnsafeMutablePointer(to: &input) { pointer in
            select(
                UnsafeMutableRawPointer(pointer), scoped.count,
                { context in
                    let input = context.assumingMemoryBound(to: ComponentExtensionInput.self)
                    let candidates = input.pointee.fallback()
                    input.pointee.candidates = candidates
                    return candidates.count
                },
                { context, index in
                    let input = context.assumingMemoryBound(to: ComponentExtensionInput.self).pointee
                    let candidate = input.candidates[index]
                    let facts = input.facts(candidate)
                    // The low three bits carry eligibility facts below the full symbol bit pattern.
                    var word = UInt64(UInt32(bitPattern: candidate.rawValue)) << 3
                    if facts.isFunction { word |= 1 }
                    if facts.isOperator { word |= 2 }
                    if facts.receiverMatches { word |= 4 }
                    return word
                }
            )
        }
        if selected == 0 { return nil }
        let rawValue = requireLeanResult(UInt32(exactly: selected - 1))
        return SymbolID(rawValue: Int32(bitPattern: rawValue))
    }
}

struct LeanNestedClassifierCompanionInvokeVisibilityPlan: Equatable {
    let action: UInt64
    let firstInvisibleIndex: UInt64
    let visibleIndices: [UInt64]
    let invisibleIndices: [UInt64]
}

extension LeanParser {
    static let nestedClassifierCompanionInvokeActionProceed: UInt64 = 0
    static let nestedClassifierCompanionInvokeActionVisibilityError: UInt64 = 1
    static let nestedClassifierCompanionInvokeActionEmptyAfterVisibility: UInt64 = 2

    static let nestedClassifierCompanionInvokeStatusVisible: UInt64 = 0
    static let nestedClassifierCompanionInvokeStatusInvisible: UInt64 = 1
    static let nestedClassifierCompanionInvokeStatusDropped: UInt64 = 2

    private static func nestedClassifierCompanionInvoke(words: [UInt64]) -> [UInt64]? {
        runScan(NestedClassifierCompanionInvokeInput(words: words))?.words
    }

    static func nestedClassifierCompanionInvokeSlots(
        objectSelfPresent: Bool,
        companionBlockPresent: Bool,
        companionPresent: Bool
    ) -> [UInt64]? {
        nestedClassifierCompanionInvoke(words: [
            0,
            objectSelfPresent ? 1 : 0,
            companionBlockPresent ? 1 : 0,
            companionPresent ? 1 : 0,
        ])
    }

    static func nestedClassifierCompanionInvokeOperatorIndices(isOperator: [Bool]) -> [UInt64]? {
        var words: [UInt64] = [1, UInt64(isOperator.count)]
        words.append(contentsOf: isOperator.map { $0 ? 1 : 0 })
        return nestedClassifierCompanionInvoke(words: words)
    }

    static func nestedClassifierCompanionInvokeVisibilityPlan(
        statuses: [UInt64]
    ) -> LeanNestedClassifierCompanionInvokeVisibilityPlan? {
        var words: [UInt64] = [2, UInt64(statuses.count)]
        words.append(contentsOf: statuses)
        guard let output = nestedClassifierCompanionInvoke(words: words),
              output.count >= 4,
              let visibleCount = Int(exactly: output[2]),
              let invisibleCount = Int(exactly: output[3]),
              output.count == 4 + visibleCount + invisibleCount
        else {
            return nil
        }
        return LeanNestedClassifierCompanionInvokeVisibilityPlan(
            action: output[0],
            firstInvisibleIndex: output[1],
            visibleIndices: Array(output[4 ..< 4 + visibleCount]),
            invisibleIndices: Array(output[(4 + visibleCount) ..< output.count])
        )
    }
}

extension LeanParser {
    private static func appendNoArgOverlapU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    /// Returns whether an existing constructor already makes the plugin's
    /// zero-argument constructor redundant. Missing default flags are false.
    static func noArgShouldSkip(
        constructors: [(parameterCount: UInt64, defaultFlags: [Bool], isPrimary: Bool)]
    ) -> Bool? {
        var input: [UInt8] = []
        appendNoArgOverlapU64(&input, UInt64(constructors.count))
        for ctor in constructors {
            appendNoArgOverlapU64(&input, ctor.parameterCount)
            appendNoArgOverlapU64(&input, UInt64(ctor.defaultFlags.count))
            input.append(contentsOf: ctor.defaultFlags.map { $0 ? 1 : 0 })
            input.append(ctor.isPrimary ? 1 : 0)
        }
        guard let result = runScan(NoArgOverlapInput(bytes: input), capacityBoost: 2),
              result.words.count == 1
        else { return nil }
        switch result.words[0] {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }
}

extension LeanParser {
    enum NominalInvokeTier: UInt8, CaseIterable {
        case member = 0
        case dispatchExtension = 1
        case scopedExtension = 2
    }

    enum NominalInvokeTierStatus: UInt8, CaseIterable {
        case empty = 0
        case inapplicable = 1
        case applicable = 2
    }

    private typealias ReadNominalInvokeTier =
        @convention(c) (UnsafeRawPointer, UInt8) -> UInt8
    private typealias SelectNominalInvokeTier =
        @convention(c) (UnsafeRawPointer, ReadNominalInvokeTier) -> UInt64
    private static let selectNominalInvokeTierEntry = featureSymbol(
        "kswiftk_lean_parser_nominal_invoke_select_tier", as: SelectNominalInvokeTier.self
    )
    private static let nominalInvokeLambdaMatchEntry = NominalInvokeApplicabilityFFIScalar(
        resolve: resolveFeatureSymbol
    )

    static func selectNominalInvokeTier(
        query: (NominalInvokeTier) -> NominalInvokeTierStatus
    ) -> NominalInvokeTier? {
        let entry = requireLeanResult(selectNominalInvokeTierEntry)
        let selected = withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { context in
                entry(context) { context, tier in
                    let read = context.assumingMemoryBound(
                        to: ((NominalInvokeTier) -> NominalInvokeTierStatus).self
                    ).pointee
                    return read(requireLeanResult(NominalInvokeTier(rawValue: tier))).rawValue
                }
            }
        }
        guard selected != 3 else { return nil }
        return requireLeanResult(UInt8(exactly: selected).flatMap(NominalInvokeTier.init(rawValue:)))
    }

    static func nominalInvokeLambdaMatchesArity(
        _ arity: Int, expectedArity: Int?, acceptsUnknownArity: Bool
    ) -> Bool {
        let result = nominalInvokeLambdaMatchEntry?.call(NominalInvokeApplicabilityFFIInput(
            arity: UInt64(arity), expected: UInt64(expectedArity ?? 0),
            hasExpected: expectedArity == nil ? 0 : 1, acceptsUnknown: acceptsUnknownArity ? 1 : 0
        ))
        return requireLeanResult(result?.isMatch)
    }
}

extension LeanParser {
    enum PostfixSuffixAction: UInt64 {
        case nullableReference = 1
        case typeArguments
        case call
        case trailingLambda
        case indexedAccess
        case incrementDecrement
        case nullAssert
        case callableReference
        case memberAccess
        case safeMemberAccess
        case labeledTrailingLambda
        case stop
    }

    struct PostfixSuffixDispatch {
        let action: PostfixSuffixAction
        let isSuffixStart: Bool
    }

    // Plain token words and the two explicit increment/decrement words do not
    // decode to the label class. Their dispatch is independent of lookahead.
    // Label words have the same Lean token class; one canonical representative
    // per such word is sufficient for a finite lookahead table. These are the
    // token classes in FrontendOperators.pfDecode and pfDispatchTokens.
    private static let postfixPlainMax = UInt64(TokenCode.suspendModifier.rawValue)
    private static let postfixPlainWords = Array(0 ... postfixPlainMax) + [2001, 2002]
    private static let postfixLabelLookaheadWords = postfixPlainWords + [1024]

    private static func buildPostfixDispatchTable(_ inputs: [PostfixDispatchInput]) -> [PostfixSuffixDispatch]? {
        guard let results = runWordBatch(inputs) else { return nil }
        var table: [PostfixSuffixDispatch] = []
        table.reserveCapacity(results.count)
        for result in results {
            guard let action = PostfixSuffixAction(rawValue: result.action), result.suffixStart <= 1 else { return nil }
            table.append(PostfixSuffixDispatch(action: action, isSuffixStart: result.suffixStart == 1))
        }
        return table
    }

    private static let postfixPlainDispatchTable = buildPostfixDispatchTable(postfixPlainWords.map {
        PostfixDispatchInput(current: $0, next: UInt64(TokenCode.nonToken.rawValue), third: UInt64(TokenCode.nonToken.rawValue))
    })

    // Initialized only when a label requires lookahead; at current token-code
    // width the single generated batch has 95 × 95 rows.
    private static let postfixLabelDispatchTable = buildPostfixDispatchTable(postfixLabelLookaheadWords.flatMap { next in
        postfixLabelLookaheadWords.map { third in
            PostfixDispatchInput(current: 1024, next: next, third: third)
        }
    })

    private static func postfixPlainIndex(_ word: UInt64) -> Int? {
        if word <= postfixPlainMax { return Int(word) }
        if word == 2001 || word == 2002 { return Int(postfixPlainMax) + Int(word - 2000) }
        return nil
    }

    private static func isPostfixLabelWord(_ word: UInt64) -> Bool {
        word >= 1024 && word <= 1024 + postfixPlainMax
    }

    private static func postfixLabelLookaheadIndex(_ word: UInt64) -> Int? {
        if isPostfixLabelWord(word) { return postfixPlainWords.count }
        return postfixPlainIndex(word)
    }

    private static func cachedPostfixDispatch(currentWord: UInt64) -> PostfixSuffixDispatch? {
        guard let index = postfixPlainIndex(currentWord) else { return nil }
        return postfixPlainDispatchTable?[index]
    }

    private static func cachedPostfixLabelDispatch(currentWord: UInt64, nextWord: UInt64, thirdWord: UInt64) -> PostfixSuffixDispatch? {
        guard isPostfixLabelWord(currentWord),
              let next = postfixLabelLookaheadIndex(nextWord),
              let third = postfixLabelLookaheadIndex(thirdWord) else { return nil }
        return postfixLabelDispatchTable?[next * postfixLabelLookaheadWords.count + third]
    }


    /// Runs the Lean postfix-loop token dispatch for up to three lookahead
    /// tokens. Missing lookahead is encoded as `nonToken` by the caller-side
    /// feature encoding before crossing the FFI boundary.
    static func postfixSuffixDispatch(
        current: TokenKind?,
        next: TokenKind?,
        third: TokenKind?,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> PostfixSuffixDispatch {
        let currentWord = postfixDispatchWord(current)
        if let cached = cachedPostfixDispatch(currentWord: currentWord) { return cached }
        let nextWord = postfixDispatchWord(next)
        let thirdWord = postfixDispatchWord(third)
        if let cached = cachedPostfixLabelDispatch(currentWord: currentWord, nextWord: nextWord, thirdWord: thirdWord) {
            return cached
        }
        guard let result = runWordBatch([PostfixDispatchInput(
            current: currentWord, next: nextWord, third: thirdWord
        )])?.first,
              let action = PostfixSuffixAction(rawValue: result.action),
              result.suffixStart <= 1
        else {
            reportUnavailable(diagnostics, at: range)
            return PostfixSuffixDispatch(action: .stop, isSuffixStart: false)
        }
        return PostfixSuffixDispatch(action: action, isSuffixStart: result.suffixStart == 1)
    }

    static func postfixSuffixAction(
        current: TokenKind?,
        next: TokenKind?,
        third: TokenKind?,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> PostfixSuffixAction {
        postfixSuffixDispatch(
            current: current,
            next: next,
            third: third,
            diagnostics: diagnostics,
            range: range
        ).action
    }

    static func postfixSuffixStart(_ kind: TokenKind) -> Bool {
        postfixSuffixDispatch(
            current: kind,
            next: nil,
            third: nil,
            diagnostics: nil,
            range: nil
        ).isSuffixStart
    }

    private static func postfixDispatchWord(_ kind: TokenKind?) -> UInt64 {
        guard let kind else { return UInt64(TokenCode.nonToken.rawValue) }
        switch kind {
        case .symbol(.plusPlus): return 2001
        case .symbol(.minusMinus): return 2002
        default:
            var word = UInt64(tokenCode(kind).rawValue)
            if kind.isLabelName { word += 1024 }
            return word
        }
    }
}

extension LeanParser {
    // The AST token encoder emits zero or one of ten flag bits. Ask Lean for
    // every pair once; preserve the ordinary word-dispatch path for other
    // callers/flag combinations and for an unavailable table.
    private static let prefixUnaryDispatchTable: [UInt64]? = {
        let flags: [UInt64] = [0] + (0 ..< 10).map { UInt64(1) << $0 }
        let inputs = flags.flatMap { current in
            flags.map { next in PrefixUnaryDispatchInput(current: current, next: next) }
        }
        guard let results = runWordBatch(inputs), results.allSatisfy({ $0.action <= 7 }) else { return nil }
        return results.map(\.action)
    }()

    private static func prefixUnaryDispatchIndex(_ word: UInt64) -> Int? {
        if word == 0 { return 0 }
        guard word.nonzeroBitCount == 1, word.trailingZeroBitCount < 10 else { return nil }
        return word.trailingZeroBitCount + 1
    }

    static func prefixUnaryDispatch(current: UInt64, next: UInt64) -> UInt64? {
        if let currentIndex = prefixUnaryDispatchIndex(current),
           let nextIndex = prefixUnaryDispatchIndex(next),
           let table = prefixUnaryDispatchTable {
            return table[currentIndex * 11 + nextIndex]
        }
        return runWordBatch([PrefixUnaryDispatchInput(current: current, next: next)])?.first?.action
    }
}

extension LeanParser {
    /// Encode one floorDiv extension candidate in the stable bit layout
    /// defined by PrimitiveFloorDivOverride.lean.
    static func primitiveFloorDivOverrideCandidateWord(
        symbolFound: Bool,
        accessible: Bool,
        callShapeMatches: Bool,
        originKnown: Bool,
        originIsUser: Bool,
        fqNameFirstIsKotlin: Bool
    ) -> UInt64 {
        var word: UInt64 = 0
        if symbolFound { word |= 1 }
        if accessible { word |= 2 }
        if callShapeMatches { word |= 4 }
        if originKnown { word |= 8 }
        if originIsUser { word |= 16 }
        if fqNameFirstIsKotlin { word |= 32 }
        return word
    }

    static func primitiveFloorDivHasUserExtension(
        receiverIsPrimitive: Bool,
        candidateWords: [UInt64]
    ) -> Bool? {
        guard let result = runScan(PrimitiveFloorDivOverrideInput(
            candidates: candidateWords,
            receiverIsPrimitive: receiverIsPrimitive
        ), capacityBoost: 1) else {
            return nil
        }
        return result.hasUserExtension
    }
}

enum LeanPropertyDelegateThisRefOperation: UInt8 {
    case accessor = 0
    case provideDelegate = 1
}

enum LeanPropertyDelegateOwnerKind: UInt8, CaseIterable {
    case none = 0
    case classOwner = 1
    case interface = 2
    case object = 3
    case enumClass = 4
    case other = 5

    var isDispatchOwner: Bool {
        switch self {
        case .classOwner, .interface, .object, .enumClass: true
        case .none, .other: false
        }
    }
}

enum LeanPropertyDelegateThisRefRoute: UInt8 {
    case nullableAny = 0
    case extensionReceiver = 1
    case implicitReceiver = 2
    case ownerTypeEmptyArgs = 3
    case ownerTypeTypeParameterArgs = 4
    case dispatchReceiver = 5
}

struct LeanPropertyDelegateThisRefPlan: Equatable {
    let route: LeanPropertyDelegateThisRefRoute
    let receiverIndex: Int?
}

extension LeanParser {
    /// Subtype bits are host type-system oracle results in implicit-receiver
    /// lookup order. Lean selects the route and the first matching index;
    /// Swift remains responsible for materializing TypeIDs.
    static func propertyDelegateThisRefPlan(
        operation: LeanPropertyDelegateThisRefOperation,
        propertyIsLocal: Bool,
        hasExtensionReceiver: Bool,
        ownerKind: LeanPropertyDelegateOwnerKind,
        hasImplicitReceiver: Bool,
        receiverSubtypes: [Bool]
    ) -> LeanPropertyDelegateThisRefPlan? {
        guard let result = runScan(PropertyDelegateThisRefInput(
            receiverSubtypes: receiverSubtypes.map { $0 ? 1 : 0 },
            operation: operation.rawValue,
            propertyIsLocal: propertyIsLocal,
            hasExtensionReceiver: hasExtensionReceiver,
            ownerKind: ownerKind.rawValue,
            hasImplicitReceiver: hasImplicitReceiver
        )), result.valid == 1,
              let route = LeanPropertyDelegateThisRefRoute(rawValue: result.route)
        else {
            return nil
        }
        if route == .dispatchReceiver {
            guard result.receiverIndexPlusOne > 0,
                  result.receiverIndexPlusOne <= UInt64(receiverSubtypes.count)
            else {
                return nil
            }
            return LeanPropertyDelegateThisRefPlan(
                route: route,
                receiverIndex: Int(result.receiverIndexPlusOne - 1)
            )
        }
        guard result.receiverIndexPlusOne == 0 else { return nil }
        return LeanPropertyDelegateThisRefPlan(route: route, receiverIndex: nil)
    }
}

// MARK: - IndexedExpressionSupport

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


// MARK: - BinaryOperators

extension LeanParser {

    private static let binaryOperatorScalarBinding: BinaryOperatorScalar? = {
        BinaryOperatorScalar(resolve: resolveFeatureSymbol)
    }()
    private static let binaryPrecedenceScalarBinding: BinaryPrecedenceScalar? = {
        BinaryPrecedenceScalar(resolve: resolveFeatureSymbol)
    }()
    private static let binaryRightAssociativeScalarBinding: BinaryRightAssociativeScalar? = {
        BinaryRightAssociativeScalar(resolve: resolveFeatureSymbol)
    }()

    private static func binaryInputCode(_ token: Token?) -> (UInt8, UInt8) {
        guard let token else { return (20, 0) }
        switch token.kind {
        case .symbol(.plus): return (1, 0)
        case .symbol(.minus): return (2, 0)
        case .symbol(.star): return (3, 0)
        case .symbol(.slash): return (4, 0)
        case .symbol(.percent): return (5, 0)
        case .symbol(.equalEqual): return (6, 0)
        case .symbol(.bangEqual): return (7, 0)
        case .symbol(.tripleEqual): return (8, 0)
        case .symbol(.notTripleEqual): return (9, 0)
        case .symbol(.lessThan): return (10, 0)
        case .symbol(.lessOrEqual): return (11, 0)
        case .symbol(.greaterThan): return (12, 0)
        case .symbol(.greaterOrEqual): return (13, 0)
        case .symbol(.ampAmp): return (14, 0)
        case .symbol(.barBar): return (15, 0)
        case .symbol(.questionColon): return (16, 0)
        case .symbol(.dotDot): return (17, 0)
        case .symbol(.dotDotLt): return (18, 0)
        case .eof: return (20, 0)
        case .identifier:
            return (19, 0)
        default:
            return (0, 0)
        }
    }

    static func binaryOperator(at token: Token?, identifierCode: UInt8, diagnostics: DiagnosticEngine?) -> BinaryOp? {
        var (tokenCode, nameCode) = binaryInputCode(token)
        if tokenCode == 19 { nameCode = identifierCode }
        guard let result = binaryOperatorScalarBinding?.call(
            BinaryOperatorInput(token: tokenCode, identifier: nameCode)
        )?.operatorCode else {
            reportUnavailable(diagnostics, at: token?.range)
            return nil
        }
        guard result != UInt8.max, let op = BinaryOp(leanCode: result) else { return nil }
        return op
    }

    static func binaryPrecedence(of op: BinaryOp, diagnostics: DiagnosticEngine?) -> Int? {
        guard let result = binaryPrecedenceScalarBinding?.call(
            BinaryPrecedenceInput(op: op.leanCode)
        )?.precedence else {
            reportUnavailable(diagnostics, at: nil)
            return nil
        }
        guard result != UInt8.max else { return nil }
        return Int(result)
    }

    static func binaryIsRightAssociative(_ op: BinaryOp, diagnostics: DiagnosticEngine?) -> Bool {
        guard let result = binaryRightAssociativeScalarBinding?.call(
            BinaryRightAssociativeInput(op: op.leanCode)
        )?.rightAssociative else {
            reportUnavailable(diagnostics, at: nil)
            return false
        }
        return result
    }
}

// MARK: - BuiltinCompoundAssignment

extension LeanParser {
    private static let builtinCompoundAssignmentScalarBinding =
        BuiltinCompoundAssignmentScalar(resolve: resolveFeatureSymbol)

    static func builtinCompoundAssignmentDecision(
        _ input: BuiltinCompoundAssignmentInput
    ) -> BuiltinCompoundAssignmentResult? {
        builtinCompoundAssignmentScalarBinding?.call(input)
    }
}

// MARK: - CompoundAssignmentScope

extension LeanParser {
    enum CompoundScopeRole: UInt8 {
        case excluded = 0
        case shadows = 1
        case property = 2
        case singleton = 3
    }

    enum CompoundScopeReceiverAction: UInt8 {
        case skip = 0
        case blocked = 1
        case rememberNullable = 2
        case select = 3
    }

    enum CompoundScopeTargetKind: UInt8 {
        case none = 0
        case implicitProperty = 1
        case lexicalProperty = 2
        case singleton = 3
    }

    enum CompoundScopeDiagnostic: UInt8 {
        case unresolved = 0
        case dslMarker = 1
        case backingField = 2
    }

    static func compoundScopeCandidate(
        kind: SymbolKind, owner: SymbolKind?, hasReceiver: Bool, explicitlyImported: Bool
    ) -> (role: CompoundScopeRole, isObjectProperty: Bool) {
        let kindCode: UInt8 = switch kind {
        case .property: 1
        case .object: 2
        default: 0
        }
        let ownerCode: UInt8 = switch owner {
        case nil: 0
        case .package: 1
        case .object: 2
        case .class, .interface: 3
        default: 4
        }
        guard let result = bindings?.scalars.compoundScopeCandidate.call(.init(
            kind: kindCode,
            ownerKind: ownerCode,
            hasReceiver: hasReceiver ? 1 : 0,
            explicitlyImported: explicitlyImported ? 1 : 0
        )), let role = CompoundScopeRole(rawValue: result.role), result.objectProperty <= 1 else {
            preconditionFailure("Lean compound assignment scope candidate classification is unavailable")
        }
        return (role, result.objectProperty == 1)
    }

    static func compoundScopeMatchesExplicitImport(_ declaration: ImportDecl, name: InternedString) -> Bool {
        guard let result = bindings?.scalars.compoundScopeImport.call(.init(
            wildcard: declaration.isWildcard ? 1 : 0,
            hasAlias: declaration.alias != nil ? 1 : 0,
            aliasMatches: declaration.alias == name ? 1 : 0,
            pathNameMatches: declaration.path.last == name ? 1 : 0
        )), result.eligible <= 1 else {
            preconditionFailure("Lean compound assignment import matching is unavailable")
        }
        return result.eligible == 1
    }

    static func compoundScopeReceiverAction(
        blocked: Bool, nullable: Bool, alreadyRemembered: Bool
    ) -> CompoundScopeReceiverAction {
        guard let result = bindings?.scalars.compoundScopeReceiver.call(.init(
            blocked: blocked ? 1 : 0,
            nullable: nullable ? 1 : 0,
            alreadyRemembered: alreadyRemembered ? 1 : 0
        )), let action = CompoundScopeReceiverAction(rawValue: result.action) else {
            preconditionFailure("Lean compound assignment receiver selection is unavailable")
        }
        return action
    }

    static func compoundScopeTarget(
        hasImplicit: Bool, hasProperty: Bool, hasSingleton: Bool, dslBlocked: Bool, backingField: Bool
    ) -> (kind: CompoundScopeTargetKind, diagnostic: CompoundScopeDiagnostic) {
        guard let result = bindings?.scalars.compoundScopeTarget.call(.init(
            hasImplicit: hasImplicit ? 1 : 0,
            hasProperty: hasProperty ? 1 : 0,
            hasSingleton: hasSingleton ? 1 : 0,
            dslBlocked: dslBlocked ? 1 : 0,
            backingField: backingField ? 1 : 0
        )), let target = CompoundScopeTargetKind(rawValue: result.chosenTarget),
              let diagnostic = CompoundScopeDiagnostic(rawValue: result.diagnostic)
        else {
            preconditionFailure("Lean compound assignment target selection is unavailable")
        }
        return (target, diagnostic)
    }
}

// MARK: - ConstantFloatingPointComparison

extension LeanParser {
    enum ConstantFloatingPointOperation: UInt8 {
        case equal = 0
        case notEqual
        case lessThan
        case lessOrEqual
        case greaterThan
        case greaterOrEqual
        case compareTo
    }

    static func evaluateConstantFloatingPoint(
        width: UInt8, semantics: UInt8, operation: ConstantFloatingPointOperation, lhs: UInt64, rhs: UInt64
    ) -> UInt8 {
        guard let result = runWordBatch([ConstantFloatingPointComparisonInput(
            widthCode: width,
            semanticsCode: semantics,
            opCode: operation.rawValue,
            lhs: lhs,
            rhs: rhs
        )])?.first, result.valid == 1 else {
            preconditionFailure("Lean constant floating-point comparison is unavailable")
        }
        return result.value
    }
}

// MARK: - ConstMemberFold

extension LeanParser {
    private typealias ConstMemberOperation = LeanBindings.ConstMemberFold.Operation
    private typealias ConstMemberType = LeanBindings.ConstMemberFold.ValueType
    private typealias ConstMemberSymbolPath = LeanBindings.ConstMemberFold.SymbolPath
    private typealias ConstMemberParameters = LeanBindings.ConstMemberFold.ParameterList

    private static func constMemberOperation(_ name: String) -> ConstMemberOperation {
        switch name {
        case "plus": .plus
        case "length": .length
        case "get": .get
        case "code": .code
        case "toInt": .toInt
        case "toLong": .toLong
        case "toFloat": .toFloat
        case "toDouble": .toDouble
        case "toChar": .toChar
        case "compareTo": .compareTo
        case "toString": .toString
        case "unaryPlus": .unaryPlus
        case "unaryMinus": .unaryMinus
        case "not": .not
        case "inv": .inv
        case "and": .and
        case "or": .or
        case "xor": .xor
        case "shl": .shl
        case "shr": .shr
        case "ushr": .ushr
        case "minus": .minus
        case "times": .times
        case "div": .div
        case "rem": .rem
        case "mod": .mod
        case "floorDiv": .floorDiv
        case "toByte": .toByte
        case "toShort": .toShort
        default: .other
        }
    }

    private static func constMemberType(_ type: TypeID?, in types: TypeSystem) -> ConstMemberType {
        guard let type else { return .other }
        return switch types.kind(of: type) {
        case .primitive(.boolean, .nonNull): .boolean
        case .primitive(.byte, .nonNull): .byte
        case .primitive(.short, .nonNull): .short
        case .primitive(.int, .nonNull): .int
        case .primitive(.long, .nonNull): .long
        case .primitive(.float, .nonNull): .float
        case .primitive(.double, .nonNull): .double
        case .primitive(.char, .nonNull): .char
        case .stringStruct(.nonNull): .string
        case .primitive(.ubyte, .nonNull): .ubyte
        case .primitive(.ushort, .nonNull): .ushort
        case .primitive(.uint, .nonNull): .uint
        case .primitive(.ulong, .nonNull): .ulong
        default: .other
        }
    }

    private static func constMemberSymbolPath(
        _ path: [InternedString]?,
        member: InternedString,
        interner: StringInterner
    ) -> ConstMemberSymbolPath {
        guard let path else { return .missing }
        let kotlin = interner.intern("kotlin")
        if path == [kotlin, member] {
            return .kotlin
        } else if path == [kotlin, interner.intern("text"), member] {
            return .kotlinText
        } else if path == [kotlin, interner.intern("String"), member] {
            return .kotlinString
        } else if path == [kotlin, interner.intern("Comparable"), member] {
            return .kotlinComparable
        }
        return .other
    }

    private static func constMemberParameters(_ parameters: [TypeID]?, in types: TypeSystem) -> ConstMemberParameters {
        guard let parameters else { return .unavailable }
        return switch parameters {
        case []: .empty
        case [types.intType]: .int
        case [types.stringType]: .string
        default: .other
        }
    }

    private static let constMemberFoldBinding = ConstMemberFoldScalar(resolve: resolveFeatureSymbol)

    static func canFoldConstMemberCall(
        _ expr: ExprID,
        ast: ASTModule,
        sema: SemaModule,
        interner: StringInterner,
        sourceManager: SourceManager?
    ) -> Bool {
        let operation: ConstMemberOperation
        let receiver: ExprID
        let member: InternedString
        let argument: ExprID?
        let arity: Int
        let spread: Bool
        switch ast.arena.expr(expr) {
        case let .indexedAccess(indexedReceiver, indices, _):
            (operation, receiver, member) = (.indexedGet, indexedReceiver, interner.intern("get"))
            (argument, arity, spread) = (indices.first, indices.count, false)
        case let .memberCall(callReceiver, callee, _, args, _):
            (operation, receiver, member) = (constMemberOperation(interner.resolve(callee)), callReceiver, callee)
            (argument, arity, spread) = (args.first?.expr, args.count, args.first?.isSpread ?? false)
        default:
            return false
        }

        let types = sema.types
        let bindings = sema.bindings
        let symbols = sema.symbols
        let receiverType = bindings.exprType(for: receiver).map(types.makeNonNullable)
        let argumentType = argument.flatMap { bindings.exprType(for: $0) }
        let nonNullArgument = argumentType.map(types.makeNonNullable)
        let callee = bindings.callBinding(for: expr)?.chosenCallee
        let symbol = callee.flatMap(symbols.symbol)
        let signature = callee.flatMap(symbols.functionSignature)
        let property = callee.flatMap { callee in
            symbols.accessorOwnerProperty(for: callee)
                ?? (symbol?.kind == .property ? callee : symbols.parentSymbol(for: callee))
        }
        let propertySymbol = property.flatMap(symbols.symbol)
        let propertyPath = propertySymbol.flatMap { property in
            property.kind == .property && property.name == member ? property.fqName : nil
        }

        var calleePath = constMemberSymbolPath(symbol?.fqName, member: member, interner: interner)
        if (operation == .floorDiv || operation == .mod), calleePath == .kotlin,
           let callee,
           !symbols.isImportedStdlibSymbol(callee),
           symbol?.declSite.flatMap({ sourceManager?.origin(of: $0.start.file) })?.isBundledStdlib != true
        {
            // A source extension in package kotlin is not automatically a
            // compiler-owned flooring declaration.
            calleePath = .other
        }
        guard let decision = constMemberFoldBinding?.call(ConstMemberFoldInput(
            operation: operation,
            receiver: constMemberType(receiverType, in: types),
            arity: UInt8(clamping: arity),
            argument: constMemberType(nonNullArgument, in: types),
            exactArgument: argumentType == nonNullArgument,
            spread: spread,
            calleePath: calleePath,
            sourceBacked: callee.map(symbols.isSourceBackedSymbol) == true,
            synthetic: symbol?.flags.contains(.synthetic) == true,
            syntheticStub: callee.map(symbols.isSyntheticStubSymbol) == true,
            function: symbol?.kind == .function,
            comparableOwner: callee.flatMap(symbols.parentSymbol) == types.comparableInterfaceSymbol,
            extensionReceiver: signature?.receiverType != nil,
            declaredReceiver: constMemberType(signature?.receiverType.map(types.makeNonNullable), in: types),
            parameters: constMemberParameters(signature?.parameterTypes, in: types),
            resultType: constMemberType(signature?.returnType, in: types),
            propertyPath: constMemberSymbolPath(propertyPath, member: member, interner: interner),
            sourceBackedProperty: property.map(symbols.isSourceBackedSymbol) == true,
            propertyReceiver: constMemberType(property.flatMap(symbols.extensionPropertyReceiverType), in: types)
        )) else {
            preconditionFailure("Lean const member folding decision is unavailable")
        }
        return decision.allowed
    }
}

// MARK: - ImplicitIntegerCoercion

extension LeanParser {
    private static let implicitIntegerCoercionBinding = ImplicitIntegerCoercionScalar(resolve: resolveFeatureSymbol)

    static func implicitIntegerCoercionConstant(_ value: Int64, target: PrimitiveType) -> KIRExprKind? {
        let targetKind: LeanBindings.IntegerLiteral.UnsignedKind? = switch target {
        case .ubyte: .ubyte
        case .ushort: .ushort
        case .uint: .uint
        case .ulong: .ulong
        default: nil
        }
        let result = requireLeanResult(implicitIntegerCoercionBinding?.call(
            ImplicitIntegerCoercionInput(target: targetKind, valueBits: UInt64(bitPattern: value))
        ))
        return switch result.literal {
        case nil: nil
        case .int: .intLiteral(value)
        case .uint: .uintLiteral(UInt64(value))
        case .ulong: .ulongLiteral(UInt64(value))
        }
    }
}

// MARK: - IndexedCompoundOperation

enum IndexedCompoundOperation {
    enum Callee: UInt8 {
        case add = 1, subtract, multiply, divide, remainder
        case floatAdd, floatSubtract, floatMultiply, floatDivide, floatRemainder
        case doubleAdd, doubleSubtract, doubleMultiply, doubleDivide, doubleRemainder
        case unsignedDivide, unsignedRemainder, concat

        var runtimeName: String {
            switch self {
            case .add: "kk_op_add"
            case .subtract: "kk_op_sub"
            case .multiply: "kk_op_mul"
            case .divide: "kk_op_div"
            case .remainder: "kk_op_mod"
            case .floatAdd: "kk_op_fadd"
            case .floatSubtract: "kk_op_fsub"
            case .floatMultiply: "kk_op_fmul"
            case .floatDivide: "kk_op_fdiv"
            case .floatRemainder: "kk_op_fmod"
            case .doubleAdd: "kk_op_dadd"
            case .doubleSubtract: "kk_op_dsub"
            case .doubleMultiply: "kk_op_dmul"
            case .doubleDivide: "kk_op_ddiv"
            case .doubleRemainder: "kk_op_dmod"
            case .unsignedDivide: "kk_op_udiv"
            case .unsignedRemainder: "kk_op_urem"
            case .concat: "__kk_string_concat_flat"
            }
        }
    }

    typealias Conversion = LeanBindings.IndexedCompoundOperation.Conversion

    struct Plan {
        let callee: Callee
        let elementConversion: Conversion
        let valueConversion: Conversion
        let resultConversion: Conversion
    }
}

extension LeanParser {
    private typealias IndexedOperandKind = LeanBindings.IndexedCompoundOperation.OperandKind

    private static func indexedOperandKind(_ kind: TypeKind) -> IndexedOperandKind {
        switch kind {
        case .stringStruct(.nonNull): .string
        case .stringStruct(.nullable): .nullableString
        case .primitive(.float, _): .float
        case .primitive(.double, _): .double
        case .primitive(.int, _): .int
        case .primitive(.long, _): .long
        case .primitive(.uint, _): .uint
        case .primitive(.ulong, _): .ulong
        case .primitive(.byte, _): .byte
        case .primitive(.short, _): .short
        case .primitive(.ubyte, _): .ubyte
        case .primitive(.ushort, _): .ushort
        default: .other
        }
    }

    private static let indexedCompoundOperationBinding = IndexedCompoundOperationScalar(
        resolve: resolveFeatureSymbol
    )

    static func indexedCompoundOperation(
        _ op: CompoundAssignOp,
        elementType: TypeID?,
        valueType: TypeID,
        resultType: TypeID,
        sema: SemaModule
    ) -> IndexedCompoundOperation.Plan? {
        let operation: UInt8 = switch op {
        case .plusAssign: 1
        case .minusAssign: 2
        case .timesAssign: 3
        case .divAssign: 4
        case .modAssign: 5
        }
        let types = sema.types
        let element = elementType.map { indexedOperandKind(types.kind(of: $0)) } ?? .other
        let rawValueKind = indexedOperandKind(types.kind(of: valueType))
        let valueKind: IndexedOperandKind
        if rawValueKind == .other {
            switch types.kind(of: types.makeNonNullable(valueType)) {
            case .primitive(.int, _): valueKind = .int
            case .primitive(.long, _): valueKind = .long
            case .primitive(.byte, _): valueKind = .byte
            case .primitive(.short, _): valueKind = .short
            default: valueKind = .other
            }
        } else {
            valueKind = rawValueKind
        }
        let resultKind = types.kind(of: resultType)
        let row = IndexedCompoundOperationInput(
            operation: operation,
            elementKind: element,
            valueKind: valueKind,
            resultKind: indexedOperandKind(resultKind),
            wrapResult: types.nullability(of: resultType) == .nonNull
        )
        guard let result = indexedCompoundOperationBinding?.call(row),
              let callee = IndexedCompoundOperation.Callee(rawValue: result.callee)
        else {
            reportUnavailable(sema.diagnostics, at: nil)
            return nil
        }
        return .init(
            callee: callee,
            elementConversion: result.elementConversion,
            valueConversion: result.valueConversion,
            resultConversion: result.resultConversion
        )
    }
}

// MARK: - LoopOperatorResolution

extension LeanParser {
    enum LoopOperatorLookupStep: UInt8 {
        case direct
        case memberExtension
        case scopedExtension
        case accept
        case stop
    }

    enum LoopOperatorLookupOutcome: UInt8 {
        case noCandidates
        case unresolvedCall
        case resolvedCall
        case receiversExhausted
    }

    enum LoopIteratorReceiverSource: UInt8 {
        case callResult
        case receiverItself
        case missing
    }

    static func isEligibleLoopOperator(
        memberExtension: Bool,
        expectedMemberExtension: Bool,
        isOperator: Bool,
        zeroParameters: Bool,
        synthetic: Bool,
        sourceBacked: Bool,
        excludesUnbackedSynthetic: Bool
    ) -> Bool {
        let result = requireLeanResult(bindings?.scalars.loopOperatorEligibility.call(
            LoopOperatorEligibilityInput(
                memberExtension: memberExtension ? 1 : 0,
                expectedMemberExtension: expectedMemberExtension ? 1 : 0,
                isOperator: isOperator ? 1 : 0,
                zeroParameters: zeroParameters ? 1 : 0,
                synthetic: synthetic ? 1 : 0,
                sourceBacked: sourceBacked ? 1 : 0,
                excludeUnbackedSynthetic: excludesUnbackedSynthetic ? 1 : 0
            )
        ))
        return result.eligible != 0
    }

    static func nextLoopOperatorLookup(
        after step: LoopOperatorLookupStep,
        outcome: LoopOperatorLookupOutcome
    ) -> LoopOperatorLookupStep {
        let result = requireLeanResult(bindings?.scalars.loopOperatorLookup.call(
            LoopOperatorLookupInput(step: step.rawValue, outcome: outcome.rawValue)
        ))
        return requireLeanResult(LoopOperatorLookupStep(rawValue: result.nextStep))
    }

    static func loopIteratorReceiverSource(
        resolvedCall: Bool,
        directIterator: Bool,
        identityExtension: Bool
    ) -> LoopIteratorReceiverSource {
        let result = requireLeanResult(bindings?.scalars.loopIteratorReceiver.call(
            LoopIteratorReceiverInput(
                resolvedCall: resolvedCall ? 1 : 0,
                directIterator: directIterator ? 1 : 0,
                identityExtension: identityExtension ? 1 : 0
            )
        ))
        return requireLeanResult(LoopIteratorReceiverSource(rawValue: result.receiver))
    }
}

// MARK: - WhenConditionDeduplication

extension LeanParser {
    static func whenConditionKey(words: [UInt64]) -> [UInt64] {
        requireLeanResult(runScan(WhenConditionDeduplicationInput(
            words: words, deduplicate: false, equalityKind: 0
        ))).words
    }

    static func whenConditionKeepMask(words: [UInt64], equalityKind: UInt64) -> [UInt64] {
        requireLeanResult(runScan(WhenConditionDeduplicationInput(
            words: words, deduplicate: true, equalityKind: equalityKind
        ))).words
    }
}

// MARK: - WhenSiblingRetry

extension LeanParser {
    enum WhenSiblingExpectation: UInt8 {
        case initial = 0
        case allCurrent = 1
        case excludingCurrent = 2
    }

    enum WhenSiblingAttempts: UInt8 {
        case skip = 0
        case primary = 1
        case primaryThenJoined = 2
    }

    private static let whenSiblingRetryGate = WhenSiblingRetryGateScalar(resolve: resolveFeatureSymbol)
    private static let whenSiblingRetryExpectation = WhenSiblingRetryExpectationScalar(resolve: resolveFeatureSymbol)
    private static let whenSiblingRetryAttempts = WhenSiblingRetryAttemptsScalar(resolve: resolveFeatureSymbol)
    private static let whenSiblingRetryFinish = WhenSiblingRetryFinishScalar(resolve: resolveFeatureSymbol)

    static func allowsWhenSiblingRetry(hasExpectedType: Bool) -> Bool {
        requireLeanResult(whenSiblingRetryGate?.call(WhenSiblingRetryGateInput(
            hasExpectedType: hasExpectedType
        ))).willPlan
    }

    static func planWhenSiblingRetry(
        types: [TypeID], errorType: TypeID, nothingType: TypeID, isRetriable: (Int) -> Bool
    ) -> (siblings: IndexSet, retries: [Int]) {
        // The low bit marks a retriable body; the upper bits preserve the TypeID bit pattern.
        let branches = types.indices.map { index in
            let type = UInt64(UInt32(bitPattern: types[index].rawValue))
            return (type << 1) | (isRetriable(index) ? 1 : 0)
        }
        let plan = requireLeanResult(runScan(WhenSiblingRetryPlanInput(
            branches: branches,
            errorType: UInt64(UInt32(bitPattern: errorType.rawValue)),
            nothingType: UInt64(UInt32(bitPattern: nothingType.rawValue))
        ), capacityBoost: types.count))
        let siblingCount = Int(plan.siblingCount)
        return (
            IndexSet(plan.positions.prefix(siblingCount).lazy.map(Int.init)),
            plan.positions.dropFirst(siblingCount).map(Int.init)
        )
    }

    static func whenSiblingExpectation(siblingCount: Int, includesCurrent: Bool) -> WhenSiblingExpectation {
        let result = requireLeanResult(whenSiblingRetryExpectation?.call(WhenSiblingRetryExpectationInput(
            siblingCount: UInt64(siblingCount), includesCurrent: includesCurrent
        )))
        return requireLeanResult(WhenSiblingExpectation(rawValue: result.source))
    }

    static func whenSiblingAttempts(wasError: Bool, conforms: Bool, hasErrors: Bool) -> WhenSiblingAttempts {
        let result = requireLeanResult(whenSiblingRetryAttempts?.call(WhenSiblingRetryAttemptsInput(
            wasError: wasError, conforms: conforms, hasErrors: hasErrors
        )))
        return requireLeanResult(WhenSiblingAttempts(rawValue: result.candidates))
    }

    static func finishWhenSiblingRetry(
        adopted: Bool, hasErrors: Bool, isNothing: Bool
    ) -> (restoreErrors: Bool, addSibling: Bool) {
        let result = requireLeanResult(whenSiblingRetryFinish?.call(WhenSiblingRetryFinishInput(
            adopted: adopted, hasErrors: hasErrors, isNothing: isNothing
        )))
        return (result.restoreErrors, result.addSibling)
    }
}

// MARK: - WhenSupport

extension LeanParser {
    static func whenBranchBodyDelimiterWord(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lParen): return 1 << 0
        case .symbol(.rParen): return 1 << 1
        case .symbol(.lBracket): return 1 << 2
        case .symbol(.rBracket): return 1 << 3
        case .symbol(.lBrace): return 1 << 4
        case .symbol(.rBrace): return 1 << 5
        case .templateExprStart: return 1 << 6
        case .templateExprEnd: return 1 << 7
        default: return 0
        }
    }

    static func whenBranchBodyConsumedCount(_ tokens: ArraySlice<Token>, bodyEndOffset: Int) -> Int {
        var input = [UInt64(bitPattern: Int64(bodyEndOffset))]
        input.reserveCapacity(1 + 2 * tokens.count)
        for token in tokens {
            input.append(UInt64(bitPattern: Int64(token.range.start.offset)))
            input.append(whenBranchBodyDelimiterWord(token.kind))
        }
        guard let result = runScan(WhenBranchBodyConsumedInput(words: input)),
              result.consumed <= UInt64(tokens.count)
        else {
            preconditionFailure("Invalid Lean when branch body consumed count")
        }
        return Int(result.consumed)
    }

    /// Runs the Lean `when` branch-body end scan.
    /// Input words: `[count, word...]`; returns the zero-based end offset in
    /// the supplied token suffix.
    static func whenBranchBodyEnd(_ input: [UInt64]) -> UInt64? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(WhenBranchBodyEndInput(words: Array(input.dropFirst()))) else { return nil }
        return result.endOffset
    }
}

extension LeanParser {
    private static func sortedUnique(_ values: [UInt64]) -> [UInt64] {
        let sorted = values.sorted()
        var unique: [UInt64] = []
        unique.reserveCapacity(sorted.count)
        for value in sorted where unique.last != value {
            unique.append(value)
        }
        return unique
    }

    static func whenCoverage(candidates: [UInt64], covered: [UInt64], hasElse: Bool) -> Bool? {
        let candidates = sortedUnique(candidates)
        let covered = sortedUnique(covered)
        var stream: [UInt64] = [UInt64(candidates.count)]
        stream.append(contentsOf: candidates)
        stream.append(UInt64(covered.count))
        stream.append(contentsOf: covered)
        guard let result = runScan(WhenCoverageInput(words: stream, hasElse: hasElse ? 1 : 0)) else { return nil }
        return result.exhaustive == 1
    }
}

enum WhenCoverageInputKind: UInt8, CaseIterable {
    case other = 0
    case booleanLiteral = 1
    case nullLiteral = 2
    case nameReference = 3
    case zeroArgumentMemberCall = 4
    case isCheck = 5
}

struct WhenCoverageInputActions: OptionSet {
    let rawValue: UInt8

    init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    static let trueCase = Self(rawValue: 1)
    static let falseCase = Self(rawValue: 2)
    static let nullCase = Self(rawValue: 4)
    static let symbolName = Self(rawValue: 8)
    static let positiveTypeCheck = Self(rawValue: 16)
    static let negatedTypeCheck = Self(rawValue: 32)
}

extension LeanParser {
    private static let whenCoverageInputPlan = WhenCoverageInputPlanScalar(resolve: resolveFeatureSymbol)

    static func whenCoverageInputActions(
        kind: WhenCoverageInputKind,
        valueIsTrue: Bool = false,
        conditionTypeIsBoolean: Bool = false,
        checksSubject: Bool = false,
        hasTargetType: Bool = false,
        isNegated: Bool = false,
        isGuarded: Bool = false
    ) -> WhenCoverageInputActions? {
        let input = WhenCoverageInputPlanInput(
            conditionKind: kind.rawValue,
            conditionValue: valueIsTrue ? 1 : 0,
            conditionTypeIsBoolean: conditionTypeIsBoolean ? 1 : 0,
            checksSubject: checksSubject ? 1 : 0,
            hasTargetType: hasTargetType ? 1 : 0,
            isNegated: isNegated ? 1 : 0,
            isGuarded: isGuarded ? 1 : 0
        )
        guard let result = whenCoverageInputPlan?.call(input) else { return nil }
        return WhenCoverageInputActions(rawValue: result.actions)
    }
}

// MARK: - ArrayClassLiteral

extension LeanParser {
    static func isArrayClassLiteral(_ words: [UInt64]) -> Bool {
        let result = requireLeanResult(runScan(ArrayClassLiteralFFIInput(words: words)))
        return requireLeanResult(result.accepted <= 1 ? result.accepted == 1 : nil)
    }
}

// MARK: - ArrayConstructorTarget

enum LeanArrayConstructorTargetPlanner {
    enum ArrayKind: UInt64 {
        case array = 0
        case booleanArray = 1
        case byteArray = 2
        case charArray = 3
        case doubleArray = 4
        case floatArray = 5
        case intArray = 6
        case longArray = 7
        case shortArray = 8
        case ubyteArray = 9
        case uintArray = 10
        case ulongArray = 11
        case ushortArray = 12

        func internedName(using knownNames: KnownCompilerNames) -> InternedString {
            switch self {
            case .array: knownNames.array
            case .booleanArray: knownNames.booleanArray
            case .byteArray: knownNames.byteArray
            case .charArray: knownNames.charArray
            case .doubleArray: knownNames.doubleArray
            case .floatArray: knownNames.floatArray
            case .intArray: knownNames.intArray
            case .longArray: knownNames.longArray
            case .shortArray: knownNames.shortArray
            case .ubyteArray: knownNames.ubyteArray
            case .uintArray: knownNames.uintArray
            case .ulongArray: knownNames.ulongArray
            case .ushortArray: knownNames.ushortArray
            }
        }
    }

    enum CandidatePlan {
        case noMatch
        case builtin(ArrayKind)
        case aliases([Int])
    }

    enum FirstArgument {
        case none
        case star
        case value(typeParameterSymbol: UInt64?)
    }

    enum ElementTypePlan {
        case none
        case expanded
        case any
    }

    struct AliasPlan {
        let arrayKind: ArrayKind
        let elementType: ElementTypePlan
    }

    static func select(
        calleeName: String,
        scopeFirstNamespaces: [String?],
        visibleDeclarationKinds: [UInt64]
    ) -> CandidatePlan {
        var words: [UInt64] = [0]
        appendText(calleeName, to: &words)
        words.append(UInt64(scopeFirstNamespaces.count))
        for namespace in scopeFirstNamespaces {
            words.append(namespace == nil ? 0 : 1)
            appendText(namespace ?? "", to: &words)
        }
        words.append(UInt64(visibleDeclarationKinds.count))
        words.append(contentsOf: visibleDeclarationKinds)
        let result = requireLeanResult(LeanParser.runScan(ArrayConstructorTargetInput(words: words)))
        guard result.words.count >= 4, result.words[0] == 1,
              let mode = Int(exactly: result.words[1]),
              let arrayKindWord = UInt64(exactly: result.words[2]),
              let itemCount = Int(exactly: result.words[3]),
              result.words.count == 4 + itemCount
        else {
            preconditionFailure("Lean array constructor candidate planner returned an invalid result")
        }
        switch mode {
        case 0:
            guard itemCount == 0 else {
                preconditionFailure("Lean array constructor no-match plan contains candidates")
            }
            return .noMatch
        case 1:
            guard itemCount == 0, let arrayKind = ArrayKind(rawValue: arrayKindWord) else {
                preconditionFailure("Lean array constructor builtin plan has an invalid array kind")
            }
            return .builtin(arrayKind)
        case 2:
            let aliases = result.words.dropFirst(4).compactMap(Int.init(exactly:))
            guard aliases.count == itemCount else {
                preconditionFailure("Lean array constructor alias plan contains an invalid candidate")
            }
            return .aliases(aliases)
        default:
            preconditionFailure("Lean array constructor candidate planner returned an unknown mode")
        }
    }

    static func planAlias(
        isClassType: Bool,
        isNonNull: Bool,
        fqName: [String],
        symbolName: String,
        firstArgument: FirstArgument,
        typeParameterSymbols: [UInt64]
    ) -> AliasPlan? {
        var words: [UInt64] = [1, isClassType ? 1 : 0, isNonNull ? 1 : 0, UInt64(fqName.count)]
        for component in fqName {
            appendText(component, to: &words)
        }
        appendText(symbolName, to: &words)
        switch firstArgument {
        case .none:
            words.append(0)
            words.append(0)
        case .star:
            words.append(1)
            words.append(0)
        case let .value(typeParameterSymbol):
            words.append(typeParameterSymbol == nil ? 2 : 3)
            words.append(typeParameterSymbol ?? 0)
        }
        words.append(UInt64(typeParameterSymbols.count))
        words.append(contentsOf: typeParameterSymbols)
        let result = requireLeanResult(LeanParser.runScan(ArrayConstructorTargetInput(words: words)))
        guard result.words.count == 4, result.words[0] == 1 else {
            preconditionFailure("Lean array constructor alias planner returned an invalid result")
        }
        guard result.words[1] == 1 else { return nil }
        guard let arrayKind = ArrayKind(rawValue: result.words[2]) else {
            preconditionFailure("Lean array constructor alias planner returned an invalid array kind")
        }
        let elementType: ElementTypePlan = switch result.words[3] {
        case 0: .none
        case 1: .expanded
        case 2: .any
        default: preconditionFailure("Lean array constructor alias planner returned an invalid element type plan")
        }
        return AliasPlan(arrayKind: arrayKind, elementType: elementType)
    }

    private static func appendText(_ text: String, to words: inout [UInt64]) {
        let bytes = Array(text.utf8)
        words.append(UInt64(bytes.count))
        words.append(contentsOf: bytes.map(UInt64.init))
    }
}
