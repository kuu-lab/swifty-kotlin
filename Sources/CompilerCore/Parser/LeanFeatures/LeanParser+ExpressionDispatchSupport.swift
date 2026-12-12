import Foundation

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
    private typealias NominalInvokeLambdaMatch =
        @convention(c) (UInt64, UInt64, UInt8, UInt8) -> UInt8

    private static let selectNominalInvokeTierEntry = featureSymbol(
        "kswiftk_lean_parser_nominal_invoke_select_tier", as: SelectNominalInvokeTier.self
    )
    private static let nominalInvokeLambdaMatchEntry = featureSymbol(
        "kswiftk_lean_parser_nominal_invoke_lambda_matches_arity", as: NominalInvokeLambdaMatch.self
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
        let entry = requireLeanResult(nominalInvokeLambdaMatchEntry)
        let result = entry(
            UInt64(arity), UInt64(expectedArity ?? 0),
            expectedArity == nil ? 0 : 1, acceptsUnknownArity ? 1 : 0
        )
        return requireLeanResult(result <= 1 ? result == 1 : nil)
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
        guard let result = runWordBatch([PostfixDispatchInput(
            current: postfixDispatchWord(current),
            next: postfixDispatchWord(next),
            third: postfixDispatchWord(third)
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
    static func prefixUnaryDispatch(_ input: [UInt64]) -> UInt64? {
        guard input.count == 3 else { return nil }
        guard let result = runWordBatch([PrefixUnaryDispatchInput(
            current: input[1],
            next: input[2]
        )])?.first else { return nil }
        return result.action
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
