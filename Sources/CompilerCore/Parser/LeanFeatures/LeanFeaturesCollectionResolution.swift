import Foundation

// MARK: - CollectionSequenceSupport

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
        receiverIsSequence: UInt8,
        receiverIsArray: UInt8,
        isSequenceStdlibFunction: UInt8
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
        operation: UInt8,
        receiverIsTracked: UInt8,
        argument: UInt8,
        hasResult: UInt8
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

    static func toCollectionRewritePlan(_ input: ToCollectionRewritePlanInput) -> UInt8? {
        guard let result = toCollectionRewritePlanScalarBinding?.call(input) else { return nil }
        return result.plan
    }
}

// MARK: - CollectionHOFRewrite

extension LeanParser {
    private static let collectionHOFRewriteScalarBinding: CollectionHOFRewriteScalar? = {
        CollectionHOFRewriteScalar(resolve: resolveFeatureSymbol)
    }()

    static func collectionHOFRewritePlan(_ input: CollectionHOFRewriteInput) -> CollectionHOFRewriteResult? {
        collectionHOFRewriteScalarBinding?.call(input)
    }
}

// MARK: - ClosedRangeInterfaceDispatch

extension LeanParser {
    static func closedRangeInterfaceLinkName(_ input: ClosedRangeInterfaceDispatchInput) -> String? {
        guard let result = runWordBatch([input])?.first else {
            preconditionFailure("Lean closed range interface dispatch is unavailable")
        }
        switch result.dispatch {
        case 0: return nil
        case 1: return "__kk_float_range_start"
        case 2: return "__kk_float_range_endInclusive"
        case 3: return "__kk_float_range_contains"
        case 4: return "__kk_float_range_isEmpty"
        case 5: return "__kk_float_range_lessThanOrEquals"
        case 6: return "__kk_double_range_start"
        case 7: return "__kk_double_range_endInclusive"
        case 8: return "__kk_double_range_contains"
        case 9: return "__kk_double_range_isEmpty"
        case 10: return "__kk_double_range_lessThanOrEquals"
        case 11: return "__kk_range_contains"
        case 12: return "__kk_range_isEmpty"
        default: preconditionFailure("Invalid Lean closed range interface dispatch: \(result.dispatch)")
        }
    }
}

// MARK: - ComparableCharSupport

extension LeanParser {
    /// Cached resolution of the generated scalar binding used by the authoritative KIR planner.
    private static let comparableCharCompareToScalarBinding: ComparableCharCompareToScalar? = {
        ComparableCharCompareToScalar(resolve: resolveFeatureSymbol)
    }()

    static func comparableCharCompareToDecision(
        singleArgument: UInt8,
        compareToName: UInt8,
        knownComparableCallee: UInt8,
        receiverShape: UInt8,
        receiverNonEscaping: UInt8,
        safeCall: UInt8,
        receiverNullable: UInt8
    ) -> ComparableCharCompareToResult? {
        comparableCharCompareToScalarBinding?.call(
            ComparableCharCompareToInput(
                singleArgument: singleArgument,
                compareToName: compareToName,
                knownComparableCallee: knownComparableCallee,
                receiverShape: receiverShape,
                receiverNonEscaping: receiverNonEscaping,
                safeCall: safeCall,
                receiverNullable: receiverNullable
            )
        )
    }
}

extension LeanParser {
    static func comparableCharComponents(
        bytes: [UInt8],
        candidateCount: Int,
        edgeCount: Int,
        badCount: Int
    ) -> [Int]? {
        guard let result = runScan(ComparableCharComponentsInput(
            bytes: bytes,
            candidateCount: UInt64(candidateCount),
            edgeCount: UInt64(edgeCount),
            badCount: UInt64(badCount)
        ), capacityBoost: candidateCount + 1), !result.words.isEmpty else { return nil }
        guard result.words[0] <= UInt64(Int.max), result.words.count == Int(result.words[0]) + 1 else { return nil }
        var seen: Set<Int> = []
        var indices: [Int] = []
        indices.reserveCapacity(Int(result.words[0]))
        for word in result.words.dropFirst() {
            guard word <= UInt64(Int.max), Int(word) < candidateCount, seen.insert(Int(word)).inserted else { return nil }
            indices.append(Int(word))
        }
        return indices
    }
}

// The raw values match ParserProofs.Runtime.ComparableCharEscape.
enum ComparableCharUseKind: UInt64, CaseIterable {
    case value = 0
    case statement = 1
    case memberReceiver = 2
    case equalOperand = 3
    case notEqualOperand = 4
    case lessThanOperand = 5
    case lessOrEqualOperand = 6
    case greaterThanOperand = 7
    case greaterOrEqualOperand = 8
    case otherBinaryOperand = 9
    case typeSubject = 10
    case whenSubject = 11
    case copySource = 12
    case assignmentValue = 13
    case compoundAssignment = 14

    init(binaryOp: BinaryOp) {
        switch binaryOp {
        case .equal: self = .equalOperand
        case .notEqual: self = .notEqualOperand
        case .lessThan: self = .lessThanOperand
        case .lessOrEqual: self = .lessOrEqualOperand
        case .greaterThan: self = .greaterThanOperand
        case .greaterOrEqual: self = .greaterOrEqualOperand
        default: self = .otherBinaryOperand
        }
    }
}

struct ComparableCharUseFlags: OptionSet {
    let rawValue: UInt64

    static let namedCompareTo = Self(rawValue: 1 << 0)
    static let singleArgument = Self(rawValue: 1 << 1)
    static let candidateTarget = Self(rawValue: 1 << 2)
    static let charValue = Self(rawValue: 1 << 3)
}

enum ComparableCharEscapeDecision: UInt64 {
    case ignore = 0
    case box = 1
    case copy = 2
}

struct ComparableCharUse {
    let kind: ComparableCharUseKind
    let flags: ComparableCharUseFlags
    let depth: UInt64
    let declarationDepth: UInt64

    init(kind: ComparableCharUseKind, flags: ComparableCharUseFlags = [], depth: UInt64 = 0, declarationDepth: UInt64 = 0) {
        self.kind = kind
        self.flags = flags
        self.depth = depth
        self.declarationDepth = declarationDepth
    }

    var legacyDecision: ComparableCharEscapeDecision {
        let captured = depth > declarationDepth
        return switch kind {
        case .assignmentValue:
            flags.contains(.charValue) ? .ignore : .box
        case .copySource:
            flags.contains(.candidateTarget) && !captured ? .copy : .box
        case .value, .otherBinaryOperand, .compoundAssignment:
            .box
        case .memberReceiver:
            flags.contains([.namedCompareTo, .singleArgument]) && !captured ? .ignore : .box
        case .statement, .equalOperand, .notEqualOperand, .lessThanOperand, .lessOrEqualOperand,
             .greaterThanOperand, .greaterOrEqualOperand, .typeSubject, .whenSubject:
            captured ? .box : .ignore
        }
    }
}

extension LeanParser {
    static func classifyComparableCharUses(_ uses: [ComparableCharUse]) -> [ComparableCharEscapeDecision]? {
        guard !uses.isEmpty else { return [] }
        let inputs = uses.map { use in
            ComparableCharEscapeInput(
                kind: use.kind.rawValue,
                flags: use.flags.rawValue,
                depth: use.depth,
                declarationDepth: use.declarationDepth
            )
        }
        guard let results = runWordBatch(inputs) else { return nil }
        var decisions: [ComparableCharEscapeDecision] = []
        decisions.reserveCapacity(results.count)
        for result in results {
            guard let decision = ComparableCharEscapeDecision(rawValue: result.decision) else { return nil }
            decisions.append(decision)
        }
        return decisions
    }
}

// MARK: - CustomIteratorSelection

extension LeanParser {
    enum IteratorCandidateSearch: UInt8 {
        case iteratorMember = 0
        case hasNextMember = 1
        case nextMember = 2
        case bundledExtension = 3
    }

    struct IteratorCandidateFacts: OptionSet {
        let rawValue: UInt8

        static let hasSymbol = Self(rawValue: 1 << 0)
        static let hasNoParameters = Self(rawValue: 1 << 1)
        static let isOperator = Self(rawValue: 1 << 2)
        static let isSynthetic = Self(rawValue: 1 << 3)
        static let isSourceBacked = Self(rawValue: 1 << 4)
        static let isFunction = Self(rawValue: 1 << 5)
        static let hasExtensionReceiver = Self(rawValue: 1 << 6)
    }

    enum IteratorCandidateDecision: Equatable {
        case candidate(Int)
        case searchBundled
        case exhausted
    }

    static func selectIteratorCandidate(
        _ search: IteratorCandidateSearch,
        facts: some Collection<IteratorCandidateFacts>
    ) -> IteratorCandidateDecision {
        let input = CustomIteratorSelectionInput(bytes: facts.map(\.rawValue), search: search.rawValue)
        guard let result = runScan(input) else {
            preconditionFailure("Lean custom iterator selection is unavailable")
        }
        switch result.decision {
        case 0: return .searchBundled
        case 1: return .exhausted
        case let word where word - 2 < UInt64(facts.count): return .candidate(Int(word - 2))
        default: preconditionFailure("Lean returned an invalid custom iterator candidate index")
        }
    }
}

// MARK: - IteratorBridgePlan

extension LeanParser {
    enum IteratorBridgeCallee: UInt8 {
        case listIterator = 0
        case rangeIterator = 1
        case rangeHasNext = 2
        case iteratorHasNext = 3
        case rangeNext = 4
        case iteratorNext = 5
        case listIteratorMember = 6
        case iteratorMember = 7
    }

    enum IteratorBridgeAction: UInt8 {
        case unchanged = 0
        case copyReceiver = 1
        case listIterator = 2
        case mapIterator = 3
        case ulongRangeIterator = 4
        case uintRangeIterator = 5
        case listHasNext = 6
        case mapHasNext = 7
        case ulongRangeHasNext = 8
        case builderHasNext = 9
        case listNext = 10
        case mapNext = 11
        case ulongRangeNext = 12
        case builderNext = 13
        case iteratorNext = 14
    }

    enum IteratorBridgeKind: UInt8 {
        case none = 0
        case list = 1
        case map = 2
        case ulongRange = 3
        case builder = 4
    }

    enum IteratorBridgeThrownChannel: UInt8 {
        case discard = 0
        case keepSlot = 1
        case preserve = 2
    }

    private static let iteratorBridgePlanBinding = IteratorBridgePlanScalar(resolve: resolveFeatureSymbol)

    static func iteratorBridgePlan(
        _ callee: IteratorBridgeCallee,
        ulongRange: Bool,
        uintType: Bool,
        list: Bool,
        set: Bool,
        map: Bool,
        ulongRangeIterator: Bool,
        listIterator: Bool,
        mapIterator: Bool,
        builder: Bool
    ) -> (action: IteratorBridgeAction, kind: IteratorBridgeKind, thrownChannel: IteratorBridgeThrownChannel)? {
        guard let result = iteratorBridgePlanBinding?.call(IteratorBridgePlanInput(
            callee: callee.rawValue,
            ulongRange: ulongRange ? 1 : 0,
            uintType: uintType ? 1 : 0,
            list: list ? 1 : 0,
            set: set ? 1 : 0,
            map: map ? 1 : 0,
            ulongRangeIterator: ulongRangeIterator ? 1 : 0,
            listIterator: listIterator ? 1 : 0,
            mapIterator: mapIterator ? 1 : 0,
            builder: builder ? 1 : 0
        )), let action = IteratorBridgeAction(rawValue: result.action),
            let kind = IteratorBridgeKind(rawValue: result.resultKind),
            let thrownChannel = IteratorBridgeThrownChannel(rawValue: result.thrownChannel)
        else {
            return nil
        }
        return (action, kind, thrownChannel)
    }
}

// MARK: - ListGroupingRewrite

extension LeanParser {
    private static let listGroupingRewriteScalarBinding: ListGroupingRewriteScalar? = {
        ListGroupingRewriteScalar(resolve: resolveFeatureSymbol)
    }()

    static func listGroupingRewritePlan(_ input: ListGroupingRewriteInput) -> ListGroupingRewriteResult? {
        listGroupingRewriteScalarBinding?.call(input)
    }
}

// MARK: - RangeMemberFallback

extension LeanParser {
    static func rangeMemberEligibility(
        receiver: MemberDispatchReceiverKind?,
        member: String,
        arity: Int
    ) -> RangeMemberFallbackResult? {
        let receiverTag: UInt8 = switch receiver {
        case .intRange: 1
        case .longRange: 2
        case .charRange: 3
        case .uintRange: 4
        case .ulongRange: 5
        case .intProgression: 6
        case .longProgression: 7
        case .charProgression: 8
        case .uintProgression: 9
        case .ulongProgression: 10
        default: 0
        }
        return runScan(RangeMemberFallbackInput(
            member: Array(member.utf8),
            receiver: receiverTag,
            arity: UInt64(arity)
        ))
    }
}

// MARK: - RangeRuntimeDispatch

extension LeanParser {
    static func rangeRuntimeLinkName(for key: MemberDispatchKey) -> String? {
        let receiver: LeanBindings.RangeRuntimeDispatch.Receiver = switch key.receiverKind {
        case .intRange: .intRange
        case .longRange: .longRange
        case .charRange: .charRange
        case .uintRange: .uintRange
        case .ulongRange: .ulongRange
        case .intProgression: .intProgression
        case .longProgression: .longProgression
        case .charProgression: .charProgression
        case .uintProgression: .uintProgression
        case .ulongProgression: .ulongProgression
        case .iterable, .list, .set, .collection, .map, .sequence, .string, .charSequence: .other
        }
        let result = requireLeanResult(runScan(RangeRuntimeDispatchInput(
            member: Array(key.memberName.utf8),
            receiver: receiver,
            arityBits: UInt64(bitPattern: Int64(key.arity))
        )))
        guard !result.bytes.isEmpty else { return nil }
        return String(decoding: result.bytes.map(UInt8.init), as: UTF8.self)
    }
}

// MARK: - MemberTransformInference

extension LeanParser {
    private typealias MemberTransformInferenceEntry = @convention(c) (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) -> UInt32

    private static let memberTransformInferenceEntry = featureSymbol(
        "kswiftk_lean_member_transform_inference", as: MemberTransformInferenceEntry.self
    )

    static func memberTransformInference(
        operation: UInt8,
        expectedUseful: UInt8,
        expectedSequence: UInt8,
        iterableAvailable: UInt8,
        sequenceAvailable: UInt8,
        isFallback: UInt8,
        emittedError: UInt8
    ) -> UInt32 {
        guard let decide = memberTransformInferenceEntry else {
            preconditionFailure("Lean member transform inference is unavailable")
        }
        return decide(
            operation,
            expectedUseful,
            expectedSequence,
            iterableAvailable,
            sequenceAvailable,
            isFallback,
            emittedError
        )
    }
}

// MARK: - SequenceAccumulationRewritePlan

extension LeanParser {
    private static let sequenceAccumulationRewriteScalarBinding: SequenceAccumulationRewritePlanScalar? = {
        SequenceAccumulationRewritePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequenceAccumulationRewriteDecision(
        operationCode: UInt8,
        isTrackedRuntimeSequence: Bool,
        argumentCount: UInt8
    ) -> SequenceAccumulationRewritePlanResult? {
        sequenceAccumulationRewriteScalarBinding?.call(
            SequenceAccumulationRewritePlanInput(
                operationCode: operationCode,
                isTrackedRuntimeSequence: isTrackedRuntimeSequence,
                argumentCount: argumentCount
            )
        )
    }
}

// MARK: - SequenceAsSequenceDecision

extension LeanParser {
    private static let sequenceAsSequenceDecisionScalarBinding: SequenceAsSequenceDecisionScalar? = {
        SequenceAsSequenceDecisionScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequenceAsSequenceDecision(
        flags: UInt64,
        argumentCount: UInt8,
        receiverStaticKind: UInt8
    ) -> SequenceAsSequenceDecisionResult? {
        sequenceAsSequenceDecisionScalarBinding?.call(
            SequenceAsSequenceDecisionInput(
                flags: flags,
                argumentCount: argumentCount,
                receiverStaticKind: receiverStaticKind
            )
        )
    }
}

// MARK: - SequencePipelineRewritePlan

extension LeanParser {
    private static let sequencePipelineRewritePlanScalarBinding: SequencePipelineRewritePlanScalar? = {
        SequencePipelineRewritePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequencePipelineRewritePlan(_ input: SequencePipelineRewritePlanInput) -> SequencePipelineRewritePlanResult? {
        sequencePipelineRewritePlanScalarBinding?.call(input)
    }
}

// MARK: - SequenceTerminalRewrite

extension LeanParser {
    private static let sequenceTerminalRewriteScalarBinding: SequenceTerminalRewriteScalar? = {
        SequenceTerminalRewriteScalar(resolve: resolveFeatureSymbol)
    }()

    static func sequenceTerminalRewrite(
        operation: UInt8,
        sequenceReceiver: Bool,
        arrayReceiver: Bool,
        rangeReceiver: Bool,
        ulongRangeReceiver: Bool,
        charRangeReceiver: Bool
    ) -> SequenceTerminalRewritePlan? {
        let request = SequenceTerminalRewriteInput(
            operation: operation,
            sequenceReceiver: sequenceReceiver ? 1 : 0,
            arrayReceiver: arrayReceiver ? 1 : 0,
            rangeReceiver: rangeReceiver ? 1 : 0,
            ulongRangeReceiver: ulongRangeReceiver ? 1 : 0,
            charRangeReceiver: charRangeReceiver ? 1 : 0
        )
        guard let result = sequenceTerminalRewriteScalarBinding?.call(request), result.plan & 0xc0 == 0,
              let action = SequenceTerminalRewriteAction(rawValue: result.plan & 0x07)
        else {
            return nil
        }
        return SequenceTerminalRewritePlan(
            action: action,
            tracksList: result.plan & 0x08 != 0,
            tracksRange: result.plan & 0x10 != 0,
            tracksCharRange: result.plan & 0x20 != 0
        )
    }
}

enum SequenceTerminalRewriteAction: UInt8, Equatable {
    case none
    case sequenceToList
    case arrayToList
    case rangeToList
    case charRangeToList
    case rangeReversed
}

struct SequenceTerminalRewritePlan: Equatable {
    let action: SequenceTerminalRewriteAction
    let tracksList: Bool
    let tracksRange: Bool
    let tracksCharRange: Bool
}

// MARK: - StringHOFInference

struct StringHOFPlan {
    enum Kind: UInt8 {
        case overload = 1
        case zipWithNext = 2
        case windowed = 3
    }

    enum Parameters: UInt8 {
        case char = 0
        case indexedChar = 1
        case charPair = 2
        case charSequence = 3
    }

    enum LambdaResult: UInt8 {
        case boolean = 0
        case nullableAny = 1
        case any = 2
        case explicit = 3
    }

    enum Result: UInt8 {
        case int = 0
        case string = 1
        case list = 2
        case sequence = 3
    }

    enum Element: UInt8 {
        case none = 0
        case body = 1
        case nonNullBody = 2
        case explicit = 3
    }

    let kind: Kind
    let parameters: Parameters
    let lambdaResult: LambdaResult
    let result: Result
    let element: Element
    let refineLambdaArgument: Bool
    let replaceUnconstrainedResult: Bool
    let invalidTransformTypeArguments: Bool
}

extension LeanParser {
    static func stringHOFPlan(
        name: String,
        argumentCount: Int,
        isString: Bool,
        isStringLike: Bool,
        typeArgumentCount: Int,
        hasExplicitType: Bool,
        hasExpectedType: Bool
    ) -> StringHOFPlan? {
        let row = requireLeanResult(runScan(StringHOFInferenceInput(
            name: Array(name.utf8),
            argumentCount: UInt64(argumentCount),
            isString: isString,
            isStringLike: isStringLike,
            typeArgumentCount: UInt64(typeArgumentCount),
            hasExplicitType: hasExplicitType,
            hasExpectedType: hasExpectedType
        )))
        guard row.kind != 0 else { return nil }
        return StringHOFPlan(
            kind: requireLeanResult(StringHOFPlan.Kind(rawValue: row.kind)),
            parameters: requireLeanResult(StringHOFPlan.Parameters(rawValue: row.parameters)),
            lambdaResult: requireLeanResult(StringHOFPlan.LambdaResult(rawValue: row.lambdaResult)),
            result: requireLeanResult(StringHOFPlan.Result(rawValue: row.result)),
            element: requireLeanResult(StringHOFPlan.Element(rawValue: row.element)),
            refineLambdaArgument: row.refineLambdaArgument,
            replaceUnconstrainedResult: row.replaceUnconstrainedResult,
            invalidTransformTypeArguments: row.invalidTransformTypeArguments
        )
    }
}

// MARK: - BinarySearchDefaultArguments

extension LeanParser {
    typealias BinarySearchArgumentPlan = LeanBindings.Runtime.BinarySearchDefaultArguments.Plan

    private static let binarySearchDefaultArgumentsBinding =
        BinarySearchDefaultArgumentsScalar(resolve: resolveFeatureSymbol)

    static func binarySearchArgumentPlan(
        defaultMask: Int64,
        argumentCount: Int,
        comparatorOverload: Bool,
        lastLabelIsToIndex: Bool
    ) -> BinarySearchArgumentPlan {
        let input = BinarySearchDefaultArgumentsInput(
            defaultMask: UInt64(bitPattern: defaultMask),
            argumentCount: UInt64(argumentCount),
            comparatorOverload: comparatorOverload,
            lastLabelIsToIndex: lastLabelIsToIndex
        )
        guard let result = binarySearchDefaultArgumentsBinding?.call(input) else {
            preconditionFailure("Lean binarySearch default argument planning failed")
        }
        return result.plan
    }
}
