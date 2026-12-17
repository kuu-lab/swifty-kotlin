import Foundation

extension LeanParser {
    private static let classRefReceiverNullabilityEntry = featureSymbol(
        "kswiftk_lean_parser_class_ref_receiver_nullability", as: WordPlan.self
    )

    static func classRefReceiverCanBeNull(_ input: [UInt64]) -> Bool? {
        guard let plan = classRefReceiverNullabilityEntry, !input.isEmpty else { return nil }
        var output: UInt64 = 0
        let count = input.withUnsafeBufferPointer {
            plan($0.baseAddress!, $0.count, &output, 1)
        }
        guard count == 1, output <= 1 else { return nil }
        return output == 1
    }
}

enum DefinitelyNullReceiverNullnessAction: UInt64 {
    case none = 0
    case queryDeclaredType = 1
}

enum DefinitelyNullReceiverPreLookupAction: UInt64 {
    case none = 0
    case lookupDeclaredMembers = 1
}

enum DefinitelyNullReceiverCandidateAction: UInt64 {
    case none = 0
    case resolveAccessible = 1
    case inaccessiblePrivate = 2
}

enum DefinitelyNullReceiverResolverOutcomeDecision: UInt64 {
    case none = 0
    case unsafeCall = 1
}

struct DefinitelyNullReceiverCandidateFact: Equatable {
    let hasSymbol: Bool
    let accessible: Bool
    let isPrivate: Bool
}

struct DefinitelyNullReceiverCandidateSelectionPlan: Equatable {
    let action: DefinitelyNullReceiverCandidateAction
    let inaccessiblePrivateIndex: Int?
    let accessibleIndexes: [Int]
}

extension LeanParser {
    static func definitelyNullReceiverNullnessAction(
        safeCall: Bool,
        lookupReceiverIsNullableNothing: Bool
    ) -> DefinitelyNullReceiverNullnessAction {
        let input = DefinitelyNullReceiverNullnessGateInput(
            safeCall: safeCall,
            lookupReceiverIsNullableNothing: lookupReceiverIsNullableNothing
        )
        let rows = requireLeanResult(runWordBatch([input]))
        precondition(rows.count == 1, "Lean definitely-null receiver nullness gate dropped its single row")
        return requireLeanResult(DefinitelyNullReceiverNullnessAction(rawValue: rows[0].action))
    }

    static func definitelyNullReceiverPreLookupAction(
        hasDeclaredType: Bool
    ) -> DefinitelyNullReceiverPreLookupAction {
        let input = DefinitelyNullReceiverPreLookupInput(hasDeclaredType: hasDeclaredType)
        let rows = requireLeanResult(runWordBatch([input]))
        precondition(rows.count == 1, "Lean definitely-null receiver pre-lookup dropped its single row")
        return requireLeanResult(DefinitelyNullReceiverPreLookupAction(rawValue: rows[0].action))
    }

    static func definitelyNullReceiverCandidateSelection(
        facts: [DefinitelyNullReceiverCandidateFact]
    ) -> DefinitelyNullReceiverCandidateSelectionPlan {
        var words = [UInt64(facts.count)]
        for fact in facts {
            words.append(fact.hasSymbol ? 1 : 0)
            words.append(fact.accessible ? 1 : 0)
            words.append(fact.isPrivate ? 1 : 0)
        }
        let result = requireLeanResult(runScan(DefinitelyNullReceiverCandidateSelectionInput(words: words)))
        precondition(result.valid, "Lean definitely-null receiver candidate selection rejected a well-formed input")
        let action = requireLeanResult(DefinitelyNullReceiverCandidateAction(rawValue: result.action))
        let accessibleIndexes = result.accessibleIndexes.map { word in
            guard let index = Int(exactly: word), index < facts.count else {
                preconditionFailure("Lean definitely-null receiver candidate selection returned an out-of-range accessible index")
            }
            return index
        }
        let inaccessiblePrivateIndex: Int?
        if result.inaccessiblePrivateIndexPlusOne == 0 {
            inaccessiblePrivateIndex = nil
        } else {
            guard let plusOne = Int(exactly: result.inaccessiblePrivateIndexPlusOne),
                  plusOne > 0, plusOne <= facts.count
            else {
                preconditionFailure("Lean definitely-null receiver candidate selection returned an out-of-range private index")
            }
            inaccessiblePrivateIndex = plusOne - 1
        }
        return DefinitelyNullReceiverCandidateSelectionPlan(
            action: action,
            inaccessiblePrivateIndex: inaccessiblePrivateIndex,
            accessibleIndexes: accessibleIndexes
        )
    }

    static func definitelyNullReceiverResolverOutcome(
        chosenCallee: Bool,
        ambiguousOverloadDiagnostic: Bool
    ) -> DefinitelyNullReceiverResolverOutcomeDecision {
        let input = DefinitelyNullReceiverResolverOutcomeInput(
            chosenCallee: chosenCallee,
            ambiguousOverloadDiagnostic: ambiguousOverloadDiagnostic
        )
        let rows = requireLeanResult(runWordBatch([input]))
        precondition(rows.count == 1, "Lean definitely-null receiver resolver outcome dropped its single row")
        return requireLeanResult(DefinitelyNullReceiverResolverOutcomeDecision(rawValue: rows[0].outcome))
    }
}

enum ImplicitMemberProbeExpressionKind: UInt64 {
    case other = 0
    case intLiteral = 1
    case longLiteral = 2
    case uintLiteral = 3
    case ulongLiteral = 4
    case floatLiteral = 5
    case doubleLiteral = 6
    case charLiteral = 7
    case nullLiteral = 8
    case boolLiteral = 9
    case stringLiteral = 10
    case stringTemplate = 11
    case nameRef = 12
    case binary = 13
    case unaryExpr = 14
}

enum ImplicitMemberProbeBinaryOperator: UInt64 {
    case notBinary = 0
    case add = 1
    case subtract = 2
    case multiply = 3
    case divide = 4
    case modulo = 5
    case equal = 6
    case notEqual = 7
    case identityEqual = 8
    case notIdentityEqual = 9
    case lessThan = 10
    case lessOrEqual = 11
    case greaterThan = 12
    case greaterOrEqual = 13
    case logicalAnd = 14
    case logicalOr = 15
    case elvis = 16
    case rangeTo = 17
    case rangeUntil = 18
    case downTo = 19
    case step = 20
    case bitwiseAnd = 21
    case bitwiseOr = 22
    case bitwiseXor = 23
    case shl = 24
    case shr = 25
    case ushr = 26
}

enum ImplicitMemberProbeUnaryOperator: UInt64 {
    case notUnary = 0
    case logicalNot = 1
    case unaryPlus = 2
    case unaryMinus = 3
}

struct ImplicitMemberProbeArgumentShape: Equatable {
    let expressionKind: ImplicitMemberProbeExpressionKind
    let binaryOperator: ImplicitMemberProbeBinaryOperator
    let unaryOperator: ImplicitMemberProbeUnaryOperator
    let unaryOperandKind: ImplicitMemberProbeExpressionKind
}

enum ImplicitMemberProbeAcquisitionMethod: UInt64 {
    case unavailable = 0
    case inferLiteral = 1
    case inferNameRefThenCompanion = 2
    case stringType = 3
    case booleanType = 4
    case inferSignedIntegerUnary = 5
}

extension LeanParser {
    static func implicitMemberProbeAcquisitionMethods(
        shapes: [ImplicitMemberProbeArgumentShape]
    ) -> [ImplicitMemberProbeAcquisitionMethod] {
        guard !shapes.isEmpty else { return [] }
        let rows = shapes.map {
            ImplicitMemberProbeInput(
                expressionKind: $0.expressionKind.rawValue,
                binaryOperator: $0.binaryOperator.rawValue,
                unaryOperator: $0.unaryOperator.rawValue,
                unaryOperandKind: $0.unaryOperandKind.rawValue
            )
        }
        let results = requireLeanResult(runWordBatch(rows))
        precondition(results.count == shapes.count, "Lean implicit-member probe dropped input-order results")
        return results.map {
            requireLeanResult(ImplicitMemberProbeAcquisitionMethod(rawValue: $0.acquisitionMethod))
        }
    }
}

extension LeanParser {
    enum ImplicitPropertyReceiverCandidate: UInt8 {
        case backingFieldOwner = 0
        case extensionReceiver = 1
        case nominalOwner = 2
        case capturedOwner = 3
        case capturedSubtype = 4
        case objectLiteralCapture = 5
        case inheritedCompanion = 6
        case activeReceiver = 7
    }

    private typealias Probe = (ImplicitPropertyReceiverCandidate) -> Bool
    private typealias ReceiverProbe = @convention(c) (UnsafeRawPointer, UInt8) -> UInt8
    private typealias ReceiverSelector = @convention(c) (UnsafeRawPointer, ReceiverProbe) -> UInt64

    private static let implicitPropertyReceiverEntry = featureSymbol(
        "kswiftk_lean_parser_select_implicit_property_receiver", as: ReceiverSelector.self
    )

    private static let probeImplicitPropertyReceiver: ReceiverProbe = { context, rawCandidate in
        guard let candidate = ImplicitPropertyReceiverCandidate(rawValue: rawCandidate) else {
            preconditionFailure("Invalid Lean implicit property receiver candidate")
        }
        return context.assumingMemoryBound(to: Probe.self).pointee(candidate) ? 1 : 0
    }

    static func selectImplicitPropertyReceiver<Receiver>(
        _ resolve: (ImplicitPropertyReceiverCandidate) -> Receiver?
    ) -> Receiver? {
        guard let entry = implicitPropertyReceiverEntry else {
            preconditionFailure("Missing Lean implicit property receiver selector")
        }
        return withoutActuallyEscaping(resolve) { resolve in
            var selected: Receiver?
            let probe: Probe = { candidate in
                selected = resolve(candidate)
                return selected != nil
            }
            let status = withUnsafePointer(to: probe) { context in
                entry(UnsafeRawPointer(context), probeImplicitPropertyReceiver)
            }
            precondition(status == (selected == nil ? 0 : 1), "Lean implicit property receiver selection failed")
            return selected
        }
    }
}

struct LeanNullabilityTag: Hashable, Sendable {
    let rawValue: UInt8

    static let nonNull = Self(rawValue: Nullability.nonNull.transportOrdinal)
    static let nullable = Self(rawValue: Nullability.nullable.transportOrdinal)
    static let platformType = Self(rawValue: Nullability.platformType.transportOrdinal)

    init(_ nullability: Nullability) {
        rawValue = nullability.transportOrdinal
    }

    private init(rawValue: UInt8) {
        self.rawValue = rawValue
    }
}

/// Oracle stage shared with `ImplicitReceiverNullability.lean` for the
/// compatibility question.
enum LeanImplicitReceiverCompatStage: UInt8 {
    case initial = 0
    case subtype = 1
    case typeParamShape = 2
    case bounds = 3
}

/// Host action returned by the Lean compatibility policy.
enum LeanImplicitReceiverCompatAction: UInt8 {
    case compatible = 0
    case incompatible = 1
    case needSubtype = 2
    case needTypeParamShape = 3
    case needBoundNullability = 4
}

/// Mutable host-side fact accumulator for one receiver-compatibility
/// question. Oracle fields are filled only when Lean requests that oracle,
/// preserving the production short-circuit order: the subtype query never
/// runs for a non-nullable receiver, and the upper bounds are fetched only
/// for a type-parameter declared receiver.
struct LeanImplicitReceiverCompatFacts {
    var callSiteNullability: LeanNullabilityTag = .nonNull
    var subtypeMatch = false
    var declaredIsTypeParam = false
    var boundsExhausted = false
    var boundNullability: LeanNullabilityTag = .nonNull

    func input(stage: LeanImplicitReceiverCompatStage) -> ImplicitReceiverNullabilityCompatibilityInput {
        ImplicitReceiverNullabilityCompatibilityInput(
            stage: stage.rawValue,
            callSiteNullability: callSiteNullability.rawValue,
            subtypeMatch: subtypeMatch,
            declaredIsTypeParam: declaredIsTypeParam,
            boundsExhausted: boundsExhausted,
            boundNullability: boundNullability.rawValue
        )
    }
}

/// Oracle stage shared with `ImplicitReceiverNullability.lean` for the
/// unsafe-call question.
enum LeanUnsafeImplicitReceiverCallStage: UInt8 {
    case initial = 0
    case afterSignature = 1
    case afterCompat = 2
}

/// Host action returned by the Lean unsafe-call policy.
enum LeanUnsafeImplicitReceiverCallAction: UInt8 {
    case safe = 0
    case unsafeCall = 1
    case needSignature = 2
    case needCompatibility = 3
}

/// Host-encoded name class shared with `ImplicitReceiverNullability.lean`.
/// `toString`, `hashCode` and `equals` are the `Any` members that stay
/// callable on a nullable receiver when their arity matches.
enum LeanImplicitReceiverNameClass: UInt8 {
    case other = 0
    case toString = 1
    case hashCode = 2
    case equals = 3
}

/// Mutable host-side fact accumulator for one unsafe-call question. The
/// member-extension, name and arity fields are consumed only after the
/// compatibility oracle answered, so the host fills them inside the
/// compatibility branch exactly as production evaluates them.
struct LeanUnsafeImplicitReceiverCallFacts {
    var supplyingNullability: LeanNullabilityTag = .nonNull
    var hasSignature = false
    var hasDeclaredReceiver = false
    var compatible = false
    var isMemberExtension = false
    var hasName = false
    var nameClass: LeanImplicitReceiverNameClass = .other
    var argCount: UInt64 = 0

    func input(stage: LeanUnsafeImplicitReceiverCallStage) -> UnsafeNullableImplicitReceiverCallInput {
        UnsafeNullableImplicitReceiverCallInput(
            stage: stage.rawValue,
            supplyingNullability: supplyingNullability.rawValue,
            hasSignature: hasSignature,
            hasDeclaredReceiver: hasDeclaredReceiver,
            compatible: compatible,
            isMemberExtension: isMemberExtension,
            hasName: hasName,
            nameClass: nameClass.rawValue,
            argCount: argCount
        )
    }
}

extension LeanParser {
    static func implicitReceiverCompatAction(
        facts: LeanImplicitReceiverCompatFacts,
        stage: LeanImplicitReceiverCompatStage
    ) -> LeanImplicitReceiverCompatAction {
        requireLeanResult(runWordBatch([facts.input(stage: stage)])?.first.flatMap {
            LeanImplicitReceiverCompatAction(rawValue: $0.action)
        })
    }

    static func unsafeImplicitReceiverCallAction(
        facts: LeanUnsafeImplicitReceiverCallFacts,
        stage: LeanUnsafeImplicitReceiverCallStage
    ) -> LeanUnsafeImplicitReceiverCallAction {
        requireLeanResult(runWordBatch([facts.input(stage: stage)])?.first.flatMap {
            LeanUnsafeImplicitReceiverCallAction(rawValue: $0.action)
        })
    }
}

extension LeanParser {
    private static let safeMemberExpressionPlanScalarBinding: SafeMemberExpressionPlanScalar? = {
        SafeMemberExpressionPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func safeMemberExpressionPlan(_ input: SafeMemberExpressionPlanInput) -> SafeMemberExpressionPlanResult? {
        safeMemberExpressionPlanScalarBinding?.call(input)
    }
}

/// Transport facts for one member-applicability candidate. Symbol words are
/// sign-extended raw symbol IDs so synthetic negative IDs round-trip exactly.
/// `receiverMask` is a little-endian 64-bit bitset over implicit-receiver
/// tower entries.
struct MemberApplicabilityScopeCandidateFacts: Equatable {
    let symbol: UInt64
    let regularNominal: Bool
    let scopeExtension: Bool
    let dslBlocked: Bool
    let visible: Bool
    let admissible: Bool
    let receiverMask: [UInt64]
}

enum MemberApplicabilityScopeVerdict: UInt64 {
    case applicable = 0
    case inapplicable = 1
    case deferred = 2
}

enum MemberApplicabilityScopeAction: UInt64 {
    case final = 0
    case probe = 1
    case retryNeeded = 2
}

struct MemberApplicabilityScopePlan: Equatable {
    let action: MemberApplicabilityScopeAction
    let receiver: Int
    let probe: [UInt64]
    let final: [UInt64]
    let excluded: [UInt64]
    let known: [UInt64]
}

extension LeanParser {
    private static let memberApplicabilityFlagRegular: UInt64 = 1
    private static let memberApplicabilityFlagScopeExtension: UInt64 = 2
    private static let memberApplicabilityFlagDslBlocked: UInt64 = 4
    private static let memberApplicabilityFlagVisible: UInt64 = 8
    private static let memberApplicabilityFlagAdmissible: UInt64 = 16

    private static func appendMemberApplicabilityCandidate(
        _ candidate: MemberApplicabilityScopeCandidateFacts,
        maskWidth: Int,
        to tokens: inout [UInt64]
    ) {
        var flags: UInt64 = 0
        if candidate.regularNominal { flags |= memberApplicabilityFlagRegular }
        if candidate.scopeExtension { flags |= memberApplicabilityFlagScopeExtension }
        if candidate.dslBlocked { flags |= memberApplicabilityFlagDslBlocked }
        if candidate.visible { flags |= memberApplicabilityFlagVisible }
        if candidate.admissible { flags |= memberApplicabilityFlagAdmissible }
        tokens.append(candidate.symbol)
        tokens.append(flags)
        for index in 0 ..< maskWidth {
            tokens.append(index < candidate.receiverMask.count ? candidate.receiverMask[index] : 0)
        }
    }

    private static func appendMemberApplicabilityCandidates(
        _ candidates: [MemberApplicabilityScopeCandidateFacts],
        maskWidth: Int,
        to tokens: inout [UInt64]
    ) {
        tokens.append(UInt64(candidates.count))
        for candidate in candidates {
            appendMemberApplicabilityCandidate(candidate, maskWidth: maskWidth, to: &tokens)
        }
    }

    private static func appendMemberApplicabilitySymbols(_ symbols: [UInt64], to tokens: inout [UInt64]) {
        tokens.append(UInt64(symbols.count))
        tokens.append(contentsOf: symbols)
    }

    private static func runMemberApplicabilityScope(_ tokens: [UInt64]) -> [UInt64] {
        guard let result = runScan(
            MemberApplicabilityScopeInput(tokens: tokens),
            capacityBoost: tokens.count + 16
        ), result.valid == 1 else {
            preconditionFailure("Lean member-applicability scope selection is unavailable")
        }
        return result.words
    }

    private static func memberApplicabilitySection(
        _ words: [UInt64],
        at start: Int
    ) -> (values: [UInt64], next: Int)? {
        guard start < words.count, words[start] <= UInt64(Int.max) else { return nil }
        let count = Int(words[start])
        guard count >= 0, start + 1 + count <= words.count else { return nil }
        return (Array(words[(start + 1) ..< (start + 1 + count)]), start + 1 + count)
    }

    private static func decodeMemberApplicabilityPlan(_ words: [UInt64]) -> MemberApplicabilityScopePlan? {
        guard words.count >= 2,
              let action = MemberApplicabilityScopeAction(rawValue: words[0]),
              words[1] <= UInt64(Int.max),
              let probe = memberApplicabilitySection(words, at: 2),
              let final = memberApplicabilitySection(words, at: probe.next),
              let excluded = memberApplicabilitySection(words, at: final.next),
              let known = memberApplicabilitySection(words, at: excluded.next),
              known.next == words.count
        else { return nil }
        return MemberApplicabilityScopePlan(
            action: action,
            receiver: Int(words[1]),
            probe: probe.values,
            final: final.values,
            excluded: excluded.values,
            known: known.values
        )
    }

    private static func memberApplicabilityPlan(_ tokens: [UInt64]) -> MemberApplicabilityScopePlan {
        guard let plan = decodeMemberApplicabilityPlan(runMemberApplicabilityScope(tokens)) else {
            preconditionFailure("Lean member-applicability scope selection returned a malformed plan")
        }
        return plan
    }

    static func memberApplicabilityScopeSeed(
        receiverCount: Int,
        original: [MemberApplicabilityScopeCandidateFacts],
        initialMembers: [MemberApplicabilityScopeCandidateFacts]
    ) -> MemberApplicabilityScopePlan {
        let maskWidth = (receiverCount + 63) / 64
        var tokens: [UInt64] = [0, UInt64(receiverCount)]
        appendMemberApplicabilityCandidates(original, maskWidth: maskWidth, to: &tokens)
        appendMemberApplicabilityCandidates(initialMembers, maskWidth: maskWidth, to: &tokens)
        return memberApplicabilityPlan(tokens)
    }

    static func memberApplicabilityScopeAfterProbe(
        verdict: MemberApplicabilityScopeVerdict,
        original: [UInt64],
        current: [UInt64],
        excluded: [UInt64]
    ) -> MemberApplicabilityScopePlan {
        var tokens: [UInt64] = [1, verdict.rawValue]
        appendMemberApplicabilitySymbols(original, to: &tokens)
        appendMemberApplicabilitySymbols(current, to: &tokens)
        appendMemberApplicabilitySymbols(excluded, to: &tokens)
        return memberApplicabilityPlan(tokens)
    }

    static func memberApplicabilityScopeRetry(
        receiverCount: Int,
        next: [MemberApplicabilityScopeCandidateFacts],
        excluded: [UInt64]
    ) -> MemberApplicabilityScopePlan {
        let maskWidth = (receiverCount + 63) / 64
        var tokens: [UInt64] = [2, UInt64(receiverCount)]
        appendMemberApplicabilityCandidates(next, maskWidth: maskWidth, to: &tokens)
        appendMemberApplicabilitySymbols(excluded, to: &tokens)
        return memberApplicabilityPlan(tokens)
    }

    static func memberApplicabilityScopeAdmission(
        excluded: Bool,
        kind: UInt8,
        dslBlocked: Bool,
        accessible: Bool
    ) -> Bool {
        guard let answer = bindings?.scalars.memberApplicabilityRetryAdmission.call(.init(
            excluded: excluded ? 1 : 0,
            kind: kind,
            dslBlocked: dslBlocked ? 1 : 0,
            accessible: accessible ? 1 : 0
        )), answer.admitted <= 1 else {
            preconditionFailure("Lean member-applicability retry admission is unavailable")
        }
        return answer.admitted == 1
    }
}

extension LeanParser {
    struct ImportedMethodShape {
        let arity: Int
        let isSuspend: Bool

        fileprivate var arityWord: UInt64 { UInt64(bitPattern: Int64(arity)) }
        fileprivate var tag: UInt64 { isSuspend ? 2 : 1 }
    }

    struct ImportedMethodCandidate {
        enum CompactBinding {
            case absent
            case other
            case function(ImportedMethodShape, signature: String?)
        }

        let symbol: SymbolID
        let compact: CompactBinding
        let shellShape: ImportedMethodShape?
    }

    private final class ImportedMethodLookup {
        let candidates: [ImportedMethodCandidate]
        let requestedSignature: String?
        let loadShape: (SymbolID) -> ImportedMethodShape?
        let mangle: (SymbolID) -> String
        var signatureBytes: NSData?

        init(
            candidates: [ImportedMethodCandidate],
            requestedSignature: String?,
            loadShape: @escaping (SymbolID) -> ImportedMethodShape?,
            mangle: @escaping (SymbolID) -> String
        ) {
            self.candidates = candidates
            self.requestedSignature = requestedSignature
            self.loadShape = loadShape
            self.mangle = mangle
        }
    }

    private typealias ReadImportedSignature = @convention(c) (
        UnsafeMutableRawPointer, UInt8, Int, UnsafeMutablePointer<Int>
    ) -> UnsafeRawPointer?
    private typealias LoadImportedMethodShape = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt64
    private typealias ResolveImportedMethod = @convention(c) (
        UnsafePointer<UInt64>?, Int, UInt64, UInt8, UnsafeMutableRawPointer,
        ReadImportedSignature, LoadImportedMethodShape
    ) -> UInt64

    private static let resolveImportedMethodEntry = featureSymbol(
        "kswiftk_lean_parser_resolve_imported_method", as: ResolveImportedMethod.self
    )

    static func resolveImportedMethod(
        shape: ImportedMethodShape,
        typeSignature: String?,
        candidates: [ImportedMethodCandidate],
        loadShape: (SymbolID) -> ImportedMethodShape?,
        mangle: (SymbolID) -> String
    ) -> SymbolID? {
        let resolve = requireLeanResult(resolveImportedMethodEntry)
        // Each row holds the symbol ID, compact binding tag and arity, and shell shape tag and arity.
        var words: [UInt64] = []
        words.reserveCapacity(candidates.count * 5)
        for candidate in candidates {
            words.append(UInt64(candidate.symbol.rawValue))
            switch candidate.compact {
            case .absent:
                words.append(contentsOf: [0, 0])
            case .other:
                words.append(contentsOf: [1, 0])
            case let .function(shape, _):
                words.append(contentsOf: [shape.tag + 1, shape.arityWord])
            }
            words.append(candidate.shellShape?.tag ?? 0)
            words.append(candidate.shellShape?.arityWord ?? 0)
        }

        let result = withoutActuallyEscaping(loadShape) { loadShape in
            withoutActuallyEscaping(mangle) { mangle in
                let lookup = ImportedMethodLookup(
                    candidates: candidates, requestedSignature: typeSignature,
                    loadShape: loadShape, mangle: mangle
                )
                return withExtendedLifetime(lookup) {
                    words.withUnsafeBufferPointer { buffer in
                        resolve(
                            buffer.baseAddress, candidates.count, shape.arityWord, shape.isSuspend ? 1 : 0,
                            Unmanaged.passUnretained(lookup).toOpaque(),
                            readImportedSignature, loadImportedMethodShape
                        )
                    }
                }
            }
        }
        precondition(result <= UInt64(candidates.count), "Invalid Lean imported method resolution result")
        return result == 0 ? nil : candidates[Int(result) - 1].symbol
    }

    private static let readImportedSignature: ReadImportedSignature = { context, source, index, count in
        let lookup = Unmanaged<ImportedMethodLookup>.fromOpaque(context).takeUnretainedValue()
        let signature: String?
        switch source {
        case 0:
            signature = lookup.requestedSignature
        case 1:
            if case let .function(_, compactSignature) = lookup.candidates[index].compact {
                signature = compactSignature
            } else {
                signature = nil
            }
        case 2:
            signature = lookup.mangle(lookup.candidates[index].symbol)
        default:
            preconditionFailure("Invalid Lean imported method signature source")
        }
        guard let signature, !signature.isEmpty else {
            count.pointee = 0
            return nil
        }
        // Swift String equality accepts canonically equivalent Unicode spellings.
        let bytes = Data(signature.precomposedStringWithCanonicalMapping.utf8) as NSData
        lookup.signatureBytes = bytes
        count.pointee = bytes.length
        return bytes.bytes
    }

    private static let loadImportedMethodShape: LoadImportedMethodShape = { context, index in
        let lookup = Unmanaged<ImportedMethodLookup>.fromOpaque(context).takeUnretainedValue()
        guard let shape = lookup.loadShape(lookup.candidates[index].symbol) else { return .max }
        return (shape.arityWord << 1) | (shape.isSuspend ? 1 : 0)
    }
}

extension LeanParser {
    /// One extension candidate row for the Lean shadow filter. Every compared
    /// signature component is an opaque equality token interned by the caller;
    /// the filter only tests components for equality, so the token values
    /// themselves carry no meaning beyond consistent assignment.
    struct ExtensionShadowCandidateRow: Equatable {
        let id: UInt64
        let fqName: UInt64
        let receiver: UInt64
        let params: UInt64
        let returnType: UInt64
        let typeParamArity: UInt64
        let isSuspend: Bool
        let isBundled: Bool
        let signaturePresent: Bool
    }

    private static let extensionShadowRowWidth = 9

    /// Runs the Lean extension shadow filter and returns the surviving
    /// candidate positions in ascending input order. Returns nil when the
    /// binding is unavailable or the transport output fails validation.
    static func shadowFilteredExtensionSurvivorIndices(
        rows: [ExtensionShadowCandidateRow]
    ) -> [Int]? {
        var words: [UInt64] = []
        words.reserveCapacity(rows.count * extensionShadowRowWidth)
        for row in rows {
            words.append(row.id)
            words.append(row.fqName)
            words.append(row.receiver)
            words.append(row.params)
            words.append(row.returnType)
            words.append(row.typeParamArity)
            words.append(row.isSuspend ? 1 : 0)
            words.append(row.isBundled ? 1 : 0)
            words.append(row.signaturePresent ? 1 : 0)
        }
        guard let result = runScan(ExtensionShadowFilterScanInput(words: words)),
              result.valid != 0,
              result.indices.count <= rows.count
        else { return nil }
        var survivors: [Int] = []
        survivors.reserveCapacity(result.indices.count)
        var previous = -1
        for word in result.indices {
            guard let index = Int(exactly: word), index >= 0, index < rows.count, index > previous else {
                return nil
            }
            previous = index
            survivors.append(index)
        }
        return survivors
    }
}
