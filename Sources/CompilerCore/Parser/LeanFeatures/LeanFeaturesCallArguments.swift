import Foundation

// MARK: - CallArgumentSupport

struct ArgumentMappingOutcome {
    let status: Int  // 0 failure, 1 missing, 2 success
    let missingPlusOne: Int
    let contextMapping: [(arg: Int, param: Int)]
    let valueMapping: [(arg: Int, param: Int)]

    var contextArgumentsByIndex: [Int: Int] {
        Dictionary(uniqueKeysWithValues: contextMapping.map { ($0.arg, $0.param) })
    }
}

extension LeanParser {
    private static let argumentMappingEntry = featureSymbol("kswiftk_lean_parser_argument_mapping", as: ArgumentMappingPlan.self)

    private typealias ArgumentMappingPlan = @convention(c) (UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>?, Int) -> UInt64

    static func argumentMapping(
        parameterCount: Int,
        argumentCount: Int,
        contextNames: [UInt64],
        contextOnly: Bool = false,
        body: [UInt64]
    ) -> ArgumentMappingOutcome? {
        guard let call = argumentMappingEntry else { return nil }
        var input: [UInt64] = [UInt64(parameterCount), UInt64(argumentCount), UInt64(contextNames.count), contextOnly ? 1 : 0]
        input.append(contentsOf: contextNames)
        input.append(contentsOf: body)
        var output = Array(repeating: UInt64.max, count: 4 + 2 * argumentCount)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard count >= 4, count <= UInt64(output.count) else { return nil }
        let status = Int(output[0])
        let missingPlusOne = Int(output[1])
        let ctxCount = Int(output[2])
        var index = 3
        var ctxMapping: [(arg: Int, param: Int)] = []
        for _ in 0 ..< ctxCount {
            guard index + 1 < Int(count) else { return nil }
            ctxMapping.append((Int(output[index]), Int(output[index + 1])))
            index += 2
        }
        guard index < Int(count) else { return nil }
        let valueCount = Int(output[index])
        index += 1
        var valueMapping: [(arg: Int, param: Int)] = []
        for _ in 0 ..< valueCount {
            guard index + 1 < Int(count) else { return nil }
            valueMapping.append((Int(output[index]), Int(output[index + 1])))
            index += 2
        }
        guard index == Int(count) else { return nil }
        return ArgumentMappingOutcome(status: status, missingPlusOne: missingPlusOne, contextMapping: ctxMapping, valueMapping: valueMapping)
    }

    private static let callableValueOrderEntry = featureSymbol("kswiftk_lean_parser_callable_value_order", as: ArgumentMappingPlan.self)

    static func callableValueArgumentOrder(
        parameterCount: Int,
        mappingCount: Int,
        argumentTargets: [UInt64]
    ) -> [Int]? {
        let call = requireLeanResult(callableValueOrderEntry)
        let input = [UInt64(parameterCount), UInt64(mappingCount)] + argumentTargets
        var order = [UInt64](repeating: 0, count: argumentTargets.count)
        let count = input.withUnsafeBufferPointer { inputBuffer in
            order.withUnsafeMutableBufferPointer { outputBuffer in
                call(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress, outputBuffer.count)
            }
        }
        guard count != 0 else { return nil }
        precondition(count == UInt64(order.count) && order.allSatisfy { $0 < count })
        return order.map(Int.init)
    }
}

extension LeanParser {
    private static let arrayListConstructorPlanScalarBinding: ArrayListConstructorPlanScalar? = {
        ArrayListConstructorPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func arrayListConstructorPlanDecision(
        argumentCount: UInt64,
        signatureParameterCount: UInt64,
        hasResolvedConstructor: UInt8,
        signatureParameterIsCollection: UInt8,
        firstArgumentIsCollection: UInt8,
        secondArgumentIsCollection: UInt8
    ) -> ArrayListConstructorPlanResult? {
        arrayListConstructorPlanScalarBinding?.call(
            ArrayListConstructorPlanInput(
                argumentCount: argumentCount,
                signatureParameterCount: signatureParameterCount,
                hasResolvedConstructor: hasResolvedConstructor,
                signatureParameterIsCollection: signatureParameterIsCollection,
                firstArgumentIsCollection: firstArgumentIsCollection,
                secondArgumentIsCollection: secondArgumentIsCollection
            )
        )
    }
}

struct ArrayMemberFallbackDecision: Equatable {
    let isSupported: Bool
    let hasValidArity: Bool
    let returnsCollection: Bool
    let resultKind: UInt8
}

extension LeanParser {
    private static let arrayMemberFallbackScalarBinding: ArrayMemberFallbackScalar? = {
        ArrayMemberFallbackScalar(resolve: resolveFeatureSymbol)
    }()

    static func arrayMemberFallbackDecision(
        memberTag: UInt8,
        argumentCount: Int
    ) -> ArrayMemberFallbackDecision? {
        guard let argumentCount = UInt8(exactly: argumentCount),
              let result = arrayMemberFallbackScalarBinding?.call(ArrayMemberFallbackInput(
                  memberTag: memberTag,
                  argumentCount: argumentCount
              )),
              result.supported <= 1,
              result.arityValid <= 1,
              result.returnsCollection <= 1,
              result.resultKind <= 8
        else {
            return nil
        }
        return ArrayMemberFallbackDecision(
            isSupported: result.supported == 1,
            hasValidArity: result.arityValid == 1,
            returnsCollection: result.returnsCollection == 1,
            resultKind: result.resultKind
        )
    }
}

extension LeanParser {
    /// Closure capture decisions run through the generated word-ABI batch
    /// dispatch: a missing word batch entry or operation key disables only
    /// this feature. Counts and indices are full-width words.
    static func closureCapturePlanDecision(captureCount: UInt64, captureIndex: UInt64) -> ClosureCapturePlanResult? {
        runWordBatch([ClosureCapturePlanInput(captureCount: captureCount, captureIndex: captureIndex)])?.first
    }
}

extension LeanParser {
    enum CompoundAssignmentLHS: UInt8 {
        case name = 0
        case indexed = 1
        case member = 2
        case safeMember = 3
        case call = 4
        case thisRef = 5
        case nullAssert = 6
        case other = 7
    }

    enum CompoundAssignmentPlan: UInt8 {
        case reject = 0
        case name = 1
        case indexed = 2
        case member = 3
        case safeMember = 4
        case callResult = 5
        case nullAssertedIndexed = 6
    }

    private typealias CompoundAssignmentScan = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int
    ) -> UInt64

    private typealias CompoundAssignmentPlanner = @convention(c) (
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
    ) -> UInt8

    private static let compoundAssignmentScanEntry = featureSymbol(
        "kswiftk_lean_parser_scan_compound_assignment", as: CompoundAssignmentScan.self
    )

    private static let compoundAssignmentPlanEntry = featureSymbol(
        "kswiftk_lean_parser_plan_compound_assignment", as: CompoundAssignmentPlanner.self
    )

    private static let readCompoundAssignmentToken: ReadToken = { state, offset in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(offset) else { return TokenCode.eof.rawValue }
        return tokenCode(tokens[offset].kind).rawValue
    }

    static func scanCompoundAssignment(
        _ tokens: ArraySlice<Token>,
        diagnostics: DiagnosticEngine?
    ) -> (index: Int, op: CompoundAssignOp)? {
        guard let scan = compoundAssignmentScanEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let encoded = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scan(UnsafeMutableRawPointer(mutating: state), readCompoundAssignmentToken, buffer.count)
            }
        }
        guard encoded != 0 else { return nil }

        // The low three bits encode the operator tag, followed by the token offset.
        let op: CompoundAssignOp
        switch encoded % 8 {
        case 1: op = .plusAssign
        case 2: op = .minusAssign
        case 3: op = .timesAssign
        case 4: op = .divAssign
        case 5: op = .modAssign
        default:
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        guard let offset = Int(exactly: encoded / 8), offset < tokens.count else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return (tokens.startIndex + offset, op)
    }

    static func planCompoundAssignment(
        _ lhs: CompoundAssignmentLHS,
        allowMemberAssign: Bool,
        explicitCall: Bool = false,
        hasTypeArguments: Bool = false,
        hasArguments: Bool = false,
        hasIndexedOperand: Bool = false,
        diagnostics: DiagnosticEngine?,
        at range: SourceRange
    ) -> CompoundAssignmentPlan? {
        guard let plan = compoundAssignmentPlanEntry,
              let result = CompoundAssignmentPlan(rawValue: plan(
                  lhs.rawValue, allowMemberAssign ? 1 : 0, explicitCall ? 1 : 0,
                  hasTypeArguments ? 1 : 0, hasArguments ? 1 : 0, hasIndexedOperand ? 1 : 0
              ))
        else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return result
    }
}

extension LeanParser {
    struct CompoundContextualGateDecision: Equatable {
        let eligible: Bool
        let shouldRetry: Bool
    }

    /// Runs the fixed-width contextual retry gate through the generated word
    /// ABI. Boolean outputs are validated before they are exposed to Sema.
    static func compoundContextualGate(
        isInferableNestedCall: Bool,
        originalIsError: Bool,
        originalContainsNothing: Bool,
        hasCandidates: Bool,
        originalResolutionClean: Bool
    ) -> CompoundContextualGateDecision? {
        guard let result = runWordBatch([CompoundContextualGateInput(
            isInferableNestedCall: isInferableNestedCall ? 1 : 0,
            originalIsError: originalIsError ? 1 : 0,
            originalContainsNothing: originalContainsNothing ? 1 : 0,
            hasCandidates: hasCandidates ? 1 : 0,
            originalResolutionClean: originalResolutionClean ? 1 : 0
        )])?.first, result.eligible <= 1, result.shouldRetry <= 1 else {
            return nil
        }
        return CompoundContextualGateDecision(
            eligible: result.eligible == 1,
            shouldRetry: result.shouldRetry == 1
        )
    }

    /// Decodes the variable-length expected-type convergence plan. Type IDs are
    /// transported as their UInt32 bit pattern; UInt64.max is the no-type
    /// sentinel and never denotes a valid Kotlin type ID.
    static func compoundContextualExpectedPlan(words: [UInt64]) -> (hasUniqueExpected: Bool, expectedType: TypeID?)? {
        guard let result = runScan(CompoundContextualPlanInput(words: words)),
              result.valid == 1, result.hasUniqueExpected <= 1
        else { return nil }

        if result.hasUniqueExpected == 0 {
            guard result.expectedType == UInt64.max else { return nil }
            return (false, nil)
        }
        guard result.expectedType <= UInt64(UInt32.max) else { return nil }
        let rawValue = Int32(bitPattern: UInt32(result.expectedType))
        guard rawValue >= 0 else { return nil }
        return (true, TypeID(rawValue: rawValue))
    }

    /// Runs the retry-diagnostic restoration rule through the generated word ABI.
    static func compoundContextualDiagnosticRestore(
        retryEmittedError: Bool,
        recoveredIsError: Bool,
        recoveredContainsError: Bool,
        hasRemovedDiagnostics: Bool
    ) -> Bool? {
        guard let result = runWordBatch([CompoundContextualDiagnosticInput(
            retryEmittedError: retryEmittedError ? 1 : 0,
            recoveredIsError: recoveredIsError ? 1 : 0,
            recoveredContainsError: recoveredContainsError ? 1 : 0,
            hasRemovedDiagnostics: hasRemovedDiagnostics ? 1 : 0
        )])?.first, result.restore <= 1 else {
            return nil
        }
        return result.restore == 1
    }
}

extension LeanParser {
    static func coroutineLauncherLambdaMarks(
        _ rows: [CoroutineLauncherLambdaInput]
    ) -> [CoroutineLauncherLambdaResult]? {
        runWordBatch(rows)
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let coroutineResumePlanScalarBinding: CoroutineResumePlanScalar? = {
        CoroutineResumePlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func coroutineResumeDecision(
        isFirstBlock: UInt8, hasTransition: UInt8, hasThrownResultSlot: UInt8,
        isMutexAcquisition: UInt8, hasOverrideSlot: UInt8, hasPlanSlot: UInt8
    ) -> CoroutineResumePlanResult? {
        coroutineResumePlanScalarBinding?.call(
            CoroutineResumePlanInput(
                isFirstBlock: isFirstBlock, hasTransition: hasTransition, hasThrownResultSlot: hasThrownResultSlot,
                isMutexAcquisition: isMutexAcquisition, hasOverrideSlot: hasOverrideSlot, hasPlanSlot: hasPlanSlot
            )
        )
    }
}

extension LeanParser {
    static func entryPointArgumentShape(
        _ input: EntryPointArgumentShapeInput
    ) -> ExecutableEntryPointArgumentMode? {
        guard let decision = runWordBatch([input])?.first, decision.accepted else { return nil }
        return decision.takesArguments ? .stringArray : .noArguments
    }
}

extension LeanParser {
    static func entryPointSelection(
        bytes: [UInt8],
        hasExplicit: Bool,
        candidateCount: Int
    ) -> Int?? {
        guard let result = runScan(EntryPointSelectionInput(
            bytes: bytes,
            hasExplicit: hasExplicit ? 1 : 0,
            candidateCount: UInt64(candidateCount)
        )), result.words.count == 2 else { return nil }
        let found = result.words[0]
        let index = result.words[1]
        guard found <= 1, index <= UInt64(Int.max) else { return nil }
        if found == 0 { return .some(nil) }
        guard Int(index) < candidateCount else { return nil }
        return .some(Int(index))
    }
}

extension LeanParser {
    // The Lean result uses UInt64.max for a hole (`_`) and for arguments at or
    // beyond the first out-of-range position; all other entries are type-parameter indexes.
    static func explicitTypeArgumentAssignmentTargets(
        argumentValidities: [Bool],
        isConstructor: Bool,
        hasConstructorOwner: Bool,
        enclosingOwnerTypeParameterCount: Int,
        memberClassTypeParameterCount: Int,
        typeParameterCount: Int
    ) -> [Int?]? {
        guard enclosingOwnerTypeParameterCount >= 0,
              memberClassTypeParameterCount >= 0,
              typeParameterCount >= 0
        else { return nil }
        guard let result = runScan(ExplicitTypeArgumentAssignmentInput(
            argumentValidities: argumentValidities.map { $0 ? 1 : 0 },
            isConstructor: isConstructor,
            hasConstructorOwner: hasConstructorOwner,
            enclosingOwnerTypeParameterCount: UInt64(enclosingOwnerTypeParameterCount),
            memberClassTypeParameterCount: UInt64(memberClassTypeParameterCount),
            typeParameterCount: UInt64(typeParameterCount)
        ), capacityBoost: argumentValidities.count + 1), result.targets.count == argumentValidities.count else {
            return nil
        }

        var targets: [Int?] = []
        targets.reserveCapacity(result.targets.count)
        for word in result.targets {
            if word == UInt64.max {
                targets.append(nil)
                continue
            }
            guard word < UInt64(typeParameterCount), word <= UInt64(Int.max) else { return nil }
            targets.append(Int(word))
        }
        return targets
    }
}

extension LeanParser {
    static func flowArgumentClosure(_ input: FlowArgumentClosureScanInput, capacityBoost: Int) -> FlowArgumentClosureScanResult? {
        runScan(input, capacityBoost: capacityBoost)
    }
}

extension LeanParser {
    static func flowBuilderRewriteDecision(
        _ input: FlowBuilderRewritePlanInput
    ) -> FlowBuilderRewritePlanResult? {
        runWordBatch([input])?.first
    }
}

extension LeanParser {
    private static let flowRewriteCandidateScalarBinding: FlowRewriteCandidateScalar? = {
        FlowRewriteCandidateScalar(resolve: resolveFeatureSymbol)
    }()

    static func flowRewriteCandidateDecision(
        hasSymbol: UInt8,
        symbolIsSynthetic: UInt8,
        symbolIsSourceBacked: UInt8,
        linkNameIsSourceBacked: UInt8,
        calleeTag: UInt8,
        argumentCount: UInt8,
        hasIntegerRuntimeTag: UInt8,
        runtimeTag: UInt8
    ) -> FlowRewriteCandidateResult? {
        flowRewriteCandidateScalarBinding?.call(
            FlowRewriteCandidateInput(
                hasSymbol: hasSymbol,
                symbolIsSynthetic: symbolIsSynthetic,
                symbolIsSourceBacked: symbolIsSourceBacked,
                linkNameIsSourceBacked: linkNameIsSourceBacked,
                calleeTag: calleeTag,
                argumentCount: argumentCount,
                hasIntegerRuntimeTag: hasIntegerRuntimeTag,
                runtimeTag: runtimeTag
            )
        )
    }
}

extension LeanParser {
    /// Serialized expression kinds shared with `ParserProofs.ImplicitItUsage`.
    enum ImplicitItExpressionKind: UInt64 {
        case stringTemplate = 1
        case nameRef = 2
        case forExpr = 3
        case whileExpr = 4
        case doWhileExpr = 5
        case localDecl = 6
        case localAssign = 7
        case memberAssign = 8
        case safeMemberAssign = 9
        case indexedAssign = 10
        case call = 11
        case memberCall = 12
        case indexedAccess = 13
        case binary = 14
        case whenExpr = 15
        case returnExpr = 16
        case ifExpr = 17
        case tryExpr = 18
        case unaryExpr = 19
        case isCheck = 20
        case asCast = 21
        case nullAssert = 22
        case safeMemberCall = 23
        case compoundAssign = 24
        case indexedCompoundAssign = 25
        case memberCompoundAssign = 26
        case throwExpr = 27
        case lambdaLiteral = 28
        case objectLiteral = 29
        case callableRef = 30
        case localFunDecl = 31
        case localNominalDecl = 32
        case blockExpr = 33
        case superRef = 34
        case thisRef = 35
        case inExpr = 36
        case notInExpr = 37
        case destructuringDecl = 38
        case forDestructuringExpr = 39
        case breakExpr = 40
        case continueExpr = 41
        case intLiteral = 42
        case longLiteral = 43
        case uintLiteral = 44
        case ulongLiteral = 45
        case floatLiteral = 46
        case doubleLiteral = 47
        case charLiteral = 48
        case nullLiteral = 49
        case boolLiteral = 50
        case stringLiteral = 51
    }

    static let implicitItReferenceFlag: UInt64 = 1
    static let implicitItLambdaImplicitFlag: UInt64 = 2
    static let implicitItLambdaExplicitItFlag: UInt64 = 4

    /// Runs the typed Lean graph scan. The input rows use the contract documented
    /// in `ParserProofs/Runtime/ImplicitItUsage.lean`; node zero is the root.
    static func implicitItUsage(words: [UInt64]) -> Bool? {
        guard let result = runScan(ImplicitItUsageInput(words: words)), result.valid != 0 else {
            return nil
        }
        return result.usesImplicitIt != 0
    }
}

extension LeanParser {
    enum IntegerLiteralKind: UInt8 {
        case int = 0
        case long = 1
        case uint = 2
        case ulong = 3
        case intMinOperand = 4
    }

    enum IntegerLiteralResult {
        case int(Int64)
        case long(Int64)
        case uint(UInt64)
        case ulong(UInt64)
        case invalidMagnitude
        case signedOverflow
        case intMinOperand(Bool)
    }

    static func decodeIntegerLiteral(_ text: String, as kind: IntegerLiteralKind) -> IntegerLiteralResult? {
        guard let result = runScan(IntegerLiteralInput(bytes: [UInt8](text.utf8), kind: kind.rawValue)) else { return nil }
        switch result.outcome {
        case 0: return .int(Int64(bitPattern: result.bits))
        case 1: return .long(Int64(bitPattern: result.bits))
        case 2: return .uint(result.bits)
        case 3: return .ulong(result.bits)
        case 4: return .invalidMagnitude
        case 5: return .signedOverflow
        case 6: return .intMinOperand(true)
        case 7: return .intMinOperand(false)
        default: return nil
        }
    }
}

extension LeanParser {
    private typealias ReadListViewInstruction = @convention(c) (UnsafeRawPointer, Int, UInt8) -> UInt64
    private typealias ScanListViewContinuation = @convention(c) (
        UnsafeRawPointer, ReadListViewInstruction, Int, UInt32
    ) -> Int

    private static let listViewContinuationEntry = featureSymbol(
        "kswiftk_lean_parser_list_view_check_continuation", as: ScanListViewContinuation.self
    )

    // The primary word packs the instruction tag in the low byte and the
    // source or jump operand above it. The second word is the copy destination.
    private static let readListViewInstruction: ReadListViewInstruction = { context, offset, field in
        let instructions = context.assumingMemoryBound(to: ArraySlice<KIRInstruction>.self).pointee
        switch instructions[instructions.startIndex + offset] {
        case .constValue:
            return 1
        case let .copy(from, to):
            if field == 1 { return UInt64(UInt32(bitPattern: to.rawValue)) }
            return (UInt64(UInt32(bitPattern: from.rawValue)) << 8) | 2
        case let .jumpIfNotNull(value, _):
            return (UInt64(UInt32(bitPattern: value.rawValue)) << 8) | 3
        default:
            return 0
        }
    }

    static func listViewCheckContinuationLength(
        _ instructions: ArraySlice<KIRInstruction>, thrown: KIRExprID
    ) -> Int? {
        guard let scan = listViewContinuationEntry else { return nil }
        let length = withUnsafePointer(to: instructions) { context in
            scan(context, readListViewInstruction, instructions.count, UInt32(bitPattern: thrown.rawValue))
        }
        guard (0 ... instructions.count).contains(length) else { return nil }
        return length
    }
}

extension LeanParser {
    private typealias ListViewMemberPredicate = @convention(c) (
        UnsafePointer<UInt8>?, Int, UnsafePointer<UInt8>?, Int
    ) -> UInt8
    private typealias ListViewNamePredicate = @convention(c) (UnsafePointer<UInt8>?, Int) -> UInt8

    private static let listViewMemberEntry = featureSymbol(
        "kswiftk_lean_parser_list_view_member_needs_check", as: ListViewMemberPredicate.self
    )
    private static let listViewBridgeEntry = featureSymbol(
        "kswiftk_lean_parser_list_view_bridge_checks_itself", as: ListViewNamePredicate.self
    )
    private static let listViewArgumentEntry = featureSymbol(
        "kswiftk_lean_parser_list_view_argument_needs_check", as: ListViewNamePredicate.self
    )

    static func listViewMemberNeedsCheck(owner: String, member: String) -> Bool {
        guard let entry = listViewMemberEntry else {
            preconditionFailure("Lean ListView member classification is unavailable")
        }
        var owner = owner
        var member = member
        let result = owner.withUTF8 { ownerBytes in
            member.withUTF8 { memberBytes in
                entry(ownerBytes.baseAddress, ownerBytes.count, memberBytes.baseAddress, memberBytes.count)
            }
        }
        precondition(result <= 1, "Lean could not classify the ListView member")
        return result == 1
    }

    static func listViewBridgeChecksItself(_ name: String) -> Bool {
        classifyListViewABIName(name, with: listViewBridgeEntry)
    }

    static func listViewArgumentNeedsCheck(_ name: String) -> Bool {
        classifyListViewABIName(name, with: listViewArgumentEntry)
    }

    private static func classifyListViewABIName(_ name: String, with entry: ListViewNamePredicate?) -> Bool {
        guard let entry else { preconditionFailure("Lean ListView ABI classification is unavailable") }
        var name = name
        let result = name.withUTF8 { entry($0.baseAddress, $0.count) }
        precondition(result <= 1, "Lean could not classify the ListView ABI name")
        return result == 1
    }
}

extension LeanParser {
    enum LongBranchKind: UInt64 {
        case long = 0
        case nothing = 1
        case int = 2
        case other = 3
    }

    private static let longBranchLiteralCandidatesEntry = featureSymbol(
        "kswiftk_lean_batch_long_branch_literal_candidates", as: LeanBatchCall.EntryPoint.self
    )

    static func longBranchLiteralCandidates(_ kinds: [LongBranchKind], pairedCount: Int) -> [Int]? {
        let input = [UInt64(pairedCount)] + kinds.map(\.rawValue)
        guard case let .success(indices) = LeanBatchCall.invoke(
            longBranchLiteralCandidatesEntry, input: input, outputCapacity: pairedCount
        ), indices.allSatisfy({ $0 < UInt64(pairedCount) }) else {
            return nil
        }
        return indices.map(Int.init)
    }
}

extension LeanParser {
    private static let constructorArgumentEndEntry = featureSymbol(
        "kswiftk_lean_parser_supertype_constructor_argument_end", as: ConstructorArgumentEnd.self
    )

    private typealias ConstructorArgumentEnd = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int
    ) -> UInt64

    private static let readConstructorArgumentToken: ReadToken = { state, index in
        let reader = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard index >= 0, index < reader.count else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(reader[index].kind).rawValue
    }

    /// Splits constructor-argument tokens at top-level commas, keeping commas
    /// nested inside groups, angle brackets, and object literal headers.
    /// Returns empty ranges for empty arguments so the caller can diagnose
    /// them, or nil when the Lean scan is unavailable.
    static func supertypeConstructorArgumentRanges(
        _ tokens: ArraySlice<Token>, diagnostics: DiagnosticEngine?
    ) -> [Range<Int>]? {
        guard !tokens.isEmpty else { return [] }
        guard let endCall = constructorArgumentEndEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state -> [Range<Int>]? in
                var ranges: [Range<Int>] = []
                var offset = 0
                while offset < buffer.count {
                    let result = endCall(
                        UnsafeMutableRawPointer(mutating: state), readConstructorArgumentToken,
                        buffer.count, offset
                    )
                    guard result > 0, let end = Int(exactly: result - 1),
                          end >= offset, end <= buffer.count
                    else {
                        reportUnavailable(diagnostics, at: buffer[offset].range)
                        return nil
                    }
                    ranges.append((tokens.startIndex + offset)..<(tokens.startIndex + end))
                    if end == buffer.count { break }
                    offset = end + 1
                }
                return ranges
            }
        }
    }
}

// MARK: - CallArgumentEligibility

extension LeanParser {
    static func acceptsCallArity(_ argumentCount: Int, signature: FunctionSignature) -> Bool {
        let defaults = signature.valueParameterHasDefaultValues
        let varargs = signature.valueParameterIsVararg
        let bytes = defaults.map { $0 ? UInt8(1) : 0 } + varargs.map { $0 ? UInt8(1) : 0 }
        let input = CallArityEligibilityInput(
            bytes: bytes, defaultCount: UInt64(defaults.count),
            parameterCount: UInt64(signature.parameterTypes.count), argumentCount: UInt64(argumentCount)
        )
        return requireLeanResult(runScan(input)).accepted != 0
    }

    static func positionalParameterIndex(_ argumentIndex: Int, signature: FunctionSignature) -> Int? {
        guard argumentIndex >= 0 else { return nil }
        let firstVararg = signature.valueParameterIsVararg.firstIndex(of: true)
        let input = PositionalParameterIndexInput(
            parameterCount: UInt64(signature.parameterTypes.count), argumentIndex: UInt64(argumentIndex),
            firstVararg: firstVararg.map(UInt64.init)
        )
        let result = requireLeanResult(bindings?.scalars.positionalParameterIndex.call(input))
        switch result.slot {
        case 1: return argumentIndex
        case 2: return firstVararg
        default: return nil
        }
    }

    static func narrowedSamCandidateIndices(
        argumentMatches: [UInt8], candidateCount: Int, checkedArgumentCount: Int
    ) -> [Int] {
        let input = SamCandidateNarrowingInput(
            bytes: argumentMatches, candidateCount: UInt64(candidateCount),
            checkedArgumentCount: UInt64(checkedArgumentCount)
        )
        let result = requireLeanResult(runScan(input, capacityBoost: candidateCount))
        return result.words.map(Int.init)
    }
}
