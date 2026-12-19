import Foundation

// MARK: - CallResolutionSupport

extension LeanParser {
    /// Operation codes this feature passes to the shared `lookahead` entry point.
    private enum CallArgumentOperation: UInt8 {
        case callArgumentList = 42
        case callArgumentsClose = 43
        case callArgumentExpressionStart = 44
        case parenthesizedLambdaFallback
    }

    private static let readSingleTokenCode: ReadToken = { state, _ in
        state.assumingMemoryBound(to: UInt32.self).pointee
    }

    enum CallArgumentListAction: UInt {
        case stop = 1, parseArgument, consumeComma, reportEmptyAndContinue, reportEmptyAndStop, reportSeparator
    }

    static func callArgumentListAction(
        _ token: Token?, parsed: Bool? = nil, advanced: Bool = false, diagnosed: Bool = false,
        diagnostics: DiagnosticEngine?
    ) -> CallArgumentListAction {
        let flags: UInt = parsed.map {
            8 | ($0 ? 1 : 0) | (advanced ? 2 : 0) | (diagnosed ? 4 : 0)
        } ?? 0
        guard let result = singleTokenLookahead(token, operation: .callArgumentList, argument: flags),
              let action = CallArgumentListAction(rawValue: result)
        else {
            reportUnavailable(diagnostics, at: token?.range)
            return .stop
        }
        return action
    }

    enum CallArgumentsCloseAction: UInt {
        case retain = 1, consumeOne, reportAtOpeningParen
    }

    static func callArgumentsCloseAction(_ token: Token?, diagnostics: DiagnosticEngine?) -> CallArgumentsCloseAction {
        guard let result = singleTokenLookahead(token, operation: .callArgumentsClose),
              let action = CallArgumentsCloseAction(rawValue: result)
        else {
            reportUnavailable(diagnostics, at: token?.range)
            return .retain
        }
        return action
    }

    enum CallArgumentExpressionStart: UInt {
        case expression = 1, lambda, parenthesizedLambda
    }

    static func callArgumentExpressionStart(
        _ first: Token?, next: Token?, diagnostics: DiagnosticEngine?
    ) -> CallArgumentExpressionStart {
        let nextCode = next.map { tokenCode($0.kind) } ?? .nonToken
        guard let result = singleTokenLookahead(first, operation: .callArgumentExpressionStart,
                                                argument: UInt(nextCode.rawValue)),
              let action = CallArgumentExpressionStart(rawValue: result)
        else {
            reportUnavailable(diagnostics, at: first?.range)
            return .expression
        }
        return action
    }

    static func parenthesizedLambdaFallback(
        _ next: Token?, start: Int, parsed: Bool, diagnostics: DiagnosticEngine?
    ) -> Int? {
        let argument = UInt(start) * 2 + (parsed ? 1 : 0)
        switch singleTokenLookahead(next, operation: .parenthesizedLambdaFallback, argument: argument) {
        case 1:
            return nil
        case let result? where result == UInt(start) + 2:
            return Int(result - 2)
        default:
            reportUnavailable(diagnostics, at: next?.range)
            return start
        }
    }

    private static func singleTokenLookahead(
        _ token: Token?, operation: CallArgumentOperation, argument: UInt = 0
    ) -> UInt? {
        guard let bindings else { return nil }
        let code = token.map { tokenCode($0.kind).rawValue } ?? TokenCode.nonToken.rawValue
        return withUnsafePointer(to: code) { state in
            bindings.lookahead(
                UnsafeMutableRawPointer(mutating: state), readSingleTokenCode, 1, 0, operation.rawValue, argument
            )
        }
    }
}

extension LeanParser {
    enum CallableConflictComparison: UInt8 {
        case skip = 0
        case source = 1
        case jvmErased = 2
    }

    struct CallableConflictDeclaration {
        fileprivate let bits: UInt8

        init(flags: SymbolFlags, isPrivate: Bool, isTopLevel: Bool, isBundledStdlib: Bool) {
            bits = (flags.contains(.expectDeclaration) ? 1 : 0)
                | (flags.contains(.actualDeclaration) ? 2 : 0)
                | (flags.contains(.synthetic) ? 4 : 0)
                | (isPrivate ? 8 : 0)
                | (isTopLevel ? 16 : 0)
                | (flags.contains(.importedLibrary) ? 32 : 0)
                | (isBundledStdlib ? 64 : 0)
        }
    }

    private typealias CallableConflictEntry = @convention(c) (UInt8, UInt8, UInt8) -> UInt8

    private static let callableConflictEntry = featureSymbol(
        "kswiftk_lean_parser_callable_conflict_comparison", as: CallableConflictEntry.self
    )

    static func callableConflictComparison(
        incoming: CallableConflictDeclaration,
        existing: CallableConflictDeclaration,
        isJVM: Bool,
        importedStub: Bool,
        differentFiles: Bool
    ) -> CallableConflictComparison? {
        guard let compare = callableConflictEntry else { return nil }
        let context: UInt8 = (isJVM ? 1 : 0) | (importedStub ? 2 : 0) | (differentFiles ? 4 : 0)
        return CallableConflictComparison(rawValue: compare(incoming.bits, existing.bits, context))
    }
}

extension LeanParser {
    enum CallableInvocationScopeQuery: UInt8 {
        case hasNominalOwner = 0
        case isMemberExtension = 1
        case importCount = 2
        case namedImport = 3
        case isSamePackage = 4
        case hasWildcardImport = 5
    }

    enum NamedCallableImport: UInt {
        case unrelated = 0
        case unaliased = 1
        case matchingAlias = 2
        case differentAlias = 3
    }

    private typealias ScopeQuery = @convention(c) (UnsafeRawPointer, UInt8, UInt) -> UInt
    private typealias ScopeEntry = @convention(c) (UInt8, UnsafeRawPointer, ScopeQuery) -> UInt8
    private static let callableInvocationScopeEntry = featureSymbol(
        "kswiftk_lean_parser_callable_invocation_scope", as: ScopeEntry.self
    )

    static func callableInvocationScopePriority(
        isLocal: Bool, query: (CallableInvocationScopeQuery, Int) -> UInt
    ) -> Int? {
        guard let entry = callableInvocationScopeEntry else { return nil }
        let priority = withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { context in
                entry(isLocal ? 1 : 0, context) { context, kind, index in
                    let query = CallableInvocationScopeQuery(rawValue: kind)!
                    return context.assumingMemoryBound(to: ((CallableInvocationScopeQuery, Int) -> UInt).self)
                        .pointee(query, Int(index))
                }
            }
        }
        return priority <= 5 ? Int(priority) : nil
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let callableInvokeABIScalarBinding: CallableInvokeABIScalar? = {
        CallableInvokeABIScalar(resolve: resolveFeatureSymbol)
    }()

    static func callableInvokeABISelection(
        contextReceiverCount: UInt64,
        valueParameterCount: UInt64,
        hasExtensionReceiver: UInt8,
        isSuspend: UInt8
    ) -> CallableInvokeABIResult? {
        callableInvokeABIScalarBinding?.call(
            CallableInvokeABIInput(
                contextReceiverCount: contextReceiverCount,
                valueParameterCount: valueParameterCount,
                hasExtensionReceiver: hasExtensionReceiver,
                isSuspend: isSuspend
            )
        )
    }
}

struct LeanFunctionTypeDescriptionFacts {
    let parameterTypeNames: [String]
    let returnTypeName: String
    let isSuspend: Bool
}

struct LeanFunctionSignatureDescriptionFacts {
    let receiverTypeName: String?
    let parameterTypeNames: [String]
    let returnTypeName: String
}

enum LeanCallableReferenceTargetKind: UInt64 {
    case missing = 0
    case constructor = 1
    case other = 2
}

enum LeanPropertyReferenceOwnerKind: UInt64 {
    case none = 0
    case `class` = 1
    case interface = 2
    case object = 3
    case enumClass = 4
    case annotationClass = 5
    case other = 6
}

extension LeanParser {
    private static func appendDescriptionU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendDescriptionBool(_ bytes: inout [UInt8], _ value: Bool) {
        appendDescriptionU64(&bytes, value ? 1 : 0)
    }

    private static func appendDescriptionString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendDescriptionU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    private static func appendDescriptionOptionalString(_ bytes: inout [UInt8], _ string: String?) {
        guard let string else {
            appendDescriptionU64(&bytes, 0)
            return
        }
        appendDescriptionU64(&bytes, 1)
        appendDescriptionString(&bytes, string)
    }

    private static func appendDescriptionStringList(_ bytes: inout [UInt8], _ strings: [String]) {
        appendDescriptionU64(&bytes, UInt64(strings.count))
        for string in strings {
            appendDescriptionString(&bytes, string)
        }
    }

    private static func decodeDescriptionString(_ words: [UInt64]) -> String? {
        guard let byteCountWord = words.first,
              byteCountWord > 0,
              byteCountWord <= UInt64(Int.max)
        else { return nil }
        let byteCount = Int(byteCountWord)
        let packed = Array(words.dropFirst())
        guard packed.count >= (byteCount + 7) / 8 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = packed[index / 8]
            let shift = UInt64((index % 8) * 8)
            bytes.append(UInt8((word >> shift) & 0xff))
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    // Transport layout: strings are UInt64-length-prefixed UTF-8, booleans are
    // one UInt64, and optional strings are a presence UInt64 followed by the
    // string when present. Lean validates exact input consumption and returns
    // a zero byte count for malformed input.
    static func renderFunctionReferenceDescription(
        name: String,
        targetKind: LeanCallableReferenceTargetKind,
        targetIsMemberExtension: Bool,
        callableType: LeanFunctionTypeDescriptionFacts?,
        signature: LeanFunctionSignatureDescriptionFacts?,
        ownerReceiverTypeName: String?,
        innerConstructorOuterTypeName: String?
    ) -> String {
        var bytes: [UInt8] = []
        appendDescriptionString(&bytes, name)
        appendDescriptionU64(&bytes, targetKind.rawValue)
        appendDescriptionBool(&bytes, targetIsMemberExtension)
        appendDescriptionBool(&bytes, callableType != nil)
        if let callableType {
            appendDescriptionStringList(&bytes, callableType.parameterTypeNames)
            appendDescriptionString(&bytes, callableType.returnTypeName)
            appendDescriptionBool(&bytes, callableType.isSuspend)
        }
        appendDescriptionBool(&bytes, signature != nil)
        if let signature {
            appendDescriptionOptionalString(&bytes, signature.receiverTypeName)
            appendDescriptionStringList(&bytes, signature.parameterTypeNames)
            appendDescriptionString(&bytes, signature.returnTypeName)
        }
        appendDescriptionOptionalString(&bytes, ownerReceiverTypeName)
        appendDescriptionOptionalString(&bytes, innerConstructorOuterTypeName)

        let result = requireLeanResult(runScan(FunctionReferenceDescriptionInput(bytes: bytes)))
        return requireLeanResult(decodeDescriptionString(result.words))
    }

    static func renderPropertyReferenceDescription(
        memberName: String,
        isMutable: Bool,
        returnTypeName: String,
        hasPropertySymbol: Bool,
        ownerKind: LeanPropertyReferenceOwnerKind,
        ownerQualifiedName: String,
        extensionReceiverTypeName: String?
    ) -> String {
        var bytes: [UInt8] = []
        appendDescriptionString(&bytes, memberName)
        appendDescriptionBool(&bytes, isMutable)
        appendDescriptionString(&bytes, returnTypeName)
        appendDescriptionBool(&bytes, hasPropertySymbol)
        appendDescriptionU64(&bytes, ownerKind.rawValue)
        appendDescriptionString(&bytes, ownerQualifiedName)
        appendDescriptionOptionalString(&bytes, extensionReceiverTypeName)

        let result = requireLeanResult(runScan(PropertyReferenceDescriptionInput(bytes: bytes)))
        return requireLeanResult(decodeDescriptionString(result.words))
    }
}

extension LeanParser {
    enum CallableReferenceContext: UInt8 {
        case unconstrained = 0
        case returnOnly = 1
        case function = 2
        case functionWithRelaxedReturn = 3
        case invalid = 4
    }

    enum CallableReferenceProbe: UInt8 {
        case returnOnly = 0
        case exactFunction = 1
        case relaxedReturn = 2
    }

    enum CallableReferenceMatch: UInt8 {
        case none = 0
        case directConcrete = 1
        case directGeneric = 2
        case adapterConcrete = 3
        case adapterGeneric = 4
    }

    private typealias ReadCallableContext = @convention(c) (UnsafeRawPointer) -> UInt8
    private typealias ProbeCallableBinding = @convention(c) (UnsafeRawPointer, UInt8, UInt32) -> UInt8
    private typealias CheckUnmatchedCallable = @convention(c) (UnsafeRawPointer, UInt32) -> UInt8
    private typealias ChooseCallableTarget = @convention(c) (
        UnsafePointer<UInt32>?, Int, UnsafeRawPointer,
        ReadCallableContext, ProbeCallableBinding, CheckUnmatchedCallable
    ) -> UInt64

    private static let chooseCallableTargetEntry = featureSymbol(
        "kswiftk_lean_parser_choose_callable_reference_target", as: ChooseCallableTarget.self
    )

    private static let callableTargetSignBit: UInt32 = 1 << 31

    private static func callableTargetSymbol(_ encoded: UInt32) -> SymbolID {
        SymbolID(rawValue: Int32(bitPattern: encoded ^ callableTargetSignBit))
    }

    private struct CallableTargetQueries {
        let expectedContext: () -> CallableReferenceContext
        let probe: (CallableReferenceProbe, SymbolID) -> CallableReferenceMatch
        let allowsUnmatched: (SymbolID) -> Bool
    }

    static func chooseCallableReferenceTarget(
        candidates: [SymbolID],
        expectedContext: @escaping () -> CallableReferenceContext,
        probe: @escaping (CallableReferenceProbe, SymbolID) -> CallableReferenceMatch,
        allowsUnmatched: @escaping (SymbolID) -> Bool
    ) -> SymbolID? {
        guard let choose = chooseCallableTargetEntry else {
            preconditionFailure("Lean callable reference target selection is unavailable")
        }
        let encodedCandidates = candidates.map { UInt32(bitPattern: $0.rawValue) ^ callableTargetSignBit }
        let queries = CallableTargetQueries(
            expectedContext: expectedContext, probe: probe, allowsUnmatched: allowsUnmatched
        )
        let result = encodedCandidates.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: queries) { pointer in
                choose(
                    buffer.baseAddress, buffer.count, UnsafeRawPointer(pointer),
                    { context in
                        context.assumingMemoryBound(to: CallableTargetQueries.self)
                            .pointee.expectedContext().rawValue
                    },
                    { context, code, candidate in
                        guard let probe = CallableReferenceProbe(rawValue: code) else {
                            preconditionFailure("Lean requested an invalid callable reference probe")
                        }
                        return context.assumingMemoryBound(to: CallableTargetQueries.self)
                            .pointee.probe(probe, LeanParser.callableTargetSymbol(candidate)).rawValue
                    },
                    { context, candidate in
                        context.assumingMemoryBound(to: CallableTargetQueries.self)
                            .pointee.allowsUnmatched(LeanParser.callableTargetSymbol(candidate)) ? 1 : 0
                    }
                )
            }
        }
        guard result != 0 else { return nil }
        guard let encoded = UInt32(exactly: result - 1) else {
            preconditionFailure("Lean callable reference target selection failed")
        }
        return callableTargetSymbol(encoded)
    }
}

extension LeanParser {
    private static let callsInPlacePromotionEntry = featureSymbol(
        "kswiftk_lean_parser_calls_in_place_promotion", as: WordPlan.self
    )

    static func callsInPlacePromotionCandidates(
        isSafeCall: Bool,
        parameterSymbols: [SymbolID],
        parameterMapping: [Int: Int],
        effects: [ContractCallsInPlaceEffect],
        initializedByArgument: [[SymbolID]]
    ) -> [SymbolID] {
        guard let entry = callsInPlacePromotionEntry else {
            preconditionFailure("Unable to run the bundled Lean callsInPlace promotion planner.")
        }

        var input: [UInt64] = [isSafeCall ? 1 : 0, UInt64(parameterSymbols.count)]
        input.append(contentsOf: parameterSymbols.map(symbolWord))
        input.append(UInt64(parameterMapping.count))
        for (argumentIndex, parameterIndex) in parameterMapping {
            input.append(UInt64(UInt(bitPattern: argumentIndex)))
            input.append(UInt64(UInt(bitPattern: parameterIndex)))
        }
        input.append(UInt64(effects.count))
        for effect in effects {
            input.append(symbolWord(effect.parameterSymbol))
            input.append(invocationKindWord(effect.kind))
        }
        input.append(UInt64(initializedByArgument.count))
        var captureCount = 0
        for symbols in initializedByArgument {
            input.append(UInt64(symbols.count))
            input.append(contentsOf: symbols.map(symbolWord))
            captureCount += symbols.count
        }

        var output = Array(repeating: UInt64(0), count: max(1, captureCount))
        let count = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, captureCount)
            }
        }
        precondition(count <= UInt64(captureCount), "Invalid result from the Lean callsInPlace promotion planner.")
        return output.prefix(Int(count)).map { SymbolID(rawValue: Int32(bitPattern: UInt32($0))) }
    }

    private static func symbolWord(_ symbol: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: symbol.rawValue))
    }

    private static func invocationKindWord(_ kind: InvocationKind) -> UInt64 {
        switch kind {
        case .unknown: 0
        case .atMostOnce: 1
        case .atLeastOnce: 2
        case .exactlyOnce: 3
        }
    }
}

extension LeanParser {
    private typealias MatchComposeCallbackCarriers = @convention(c) (
        UnsafePointer<UInt8>, UnsafePointer<Int>, Int, UnsafePointer<UInt>, Int, Int
    ) -> Int32

    private static let matchComposeCallbackCarriers = featureSymbol(
        "kswiftk_lean_parser_matches_compose_callback_carriers", as: MatchComposeCallbackCarriers.self
    )

    static func matchesComposeCallbackCarriers(
        physical: [JVMValueType], logical: [JVMValueType], callbacks: Set<Int>, leadingParameterCount: Int
    ) -> Bool {
        guard physical.count == logical.count, !physical.isEmpty, !callbacks.isEmpty else { return false }
        let match = requireLeanResult(matchComposeCallbackCarriers)
        var bytes: [UInt8] = []
        var offsets = [0]
        for parameter in physical + logical {
            // Preserve Swift String equality for canonically equivalent descriptor spellings.
            bytes.append(contentsOf: parameter.descriptor.precomposedStringWithCanonicalMapping.utf8)
            offsets.append(bytes.count)
        }
        let indices = callbacks.map { UInt(bitPattern: $0) }
        let result = bytes.withUnsafeBufferPointer { bytes in
            offsets.withUnsafeBufferPointer { offsets in
                indices.withUnsafeBufferPointer { indices in
                    match(bytes.baseAddress!, offsets.baseAddress!, offsets.count - 1,
                          indices.baseAddress!, indices.count, leadingParameterCount)
                }
            }
        }
        switch result {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean did not return a valid Compose callback carrier match.")
        }
    }
}

enum EnumConstructorPropertyAccess: UInt8 {
    case getter = 1
    case setter = 2

    var prefix: String {
        switch self {
        case .getter: EnumPropertyHelperNames.getterPrefix
        case .setter: EnumPropertyHelperNames.setterPrefix
        }
    }
}

struct EnumConstructorPropertyPlaceholder: Equatable {
    let access: EnumConstructorPropertyAccess
    let classIDBits: UInt32
    let propertyName: String
    let helperName: String
}

enum EnumConstructorPropertyParseOutcome: Equatable {
    case noMatch
    case match(EnumConstructorPropertyPlaceholder)
}

struct EnumConstructorPropertyRewritePlan: Equatable {
    let rewrite: Bool
    let useExistingResult: Bool
    let resultTypeBits: UInt32
}

extension LeanParser {
    /// Parses the ID-bearing placeholder callee through the generated typed
    /// Lean scan binding. `nil` means the typed transport itself failed;
    /// `.noMatch` is the proven parser's decision to keep the instruction.
    static func enumConstructorPropertyParse(
        callee: String,
        argumentCount: Int,
        symbolIsNil: Bool
    ) -> EnumConstructorPropertyParseOutcome? {
        guard argumentCount >= 0 else { return nil }
        let calleeBytes = Array(callee.utf8)
        guard let result = runScan(
            EnumConstructorPropertyParseInput(
                bytes: calleeBytes,
                argumentCount: UInt64(argumentCount),
                symbolIsNil: symbolIsNil
            ),
            // The packed result carries both the property and the stable
            // helper, so it can asymptotically be twice the callee size.
            capacityBoost: (calleeBytes.count + 7) / 8
        ) else { return nil }

        guard result.valid else {
            guard result.access == 0, result.classIDBits == 0,
                  result.propertyByteCount == 0, result.helperByteCount == 0,
                  result.packedBytes.isEmpty
            else { return nil }
            return .noMatch
        }
        guard let access = EnumConstructorPropertyAccess(rawValue: result.access),
              result.propertyByteCount <= UInt64(Int.max),
              result.helperByteCount <= UInt64(Int.max)
        else { return nil }

        let propertyCount = Int(result.propertyByteCount)
        let helperCount = Int(result.helperByteCount)
        let (byteCount, byteCountOverflowed) = propertyCount.addingReportingOverflow(helperCount)
        guard propertyCount > 0, !byteCountOverflowed,
              result.packedBytes.count == (byteCount + 7) / 8
        else { return nil }

        var bytes: [UInt8] = []
        bytes.reserveCapacity(byteCount)
        for index in 0 ..< byteCount {
            let word = result.packedBytes[index / 8]
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64((index % 8) * 8)))
        }
        let propertyBytes = Array(bytes.prefix(propertyCount))
        let helperBytes = Array(bytes.dropFirst(propertyCount))
        guard helperBytes.count == helperCount else { return nil }

        // Transport validation only: the stable helper is constructed in Lean
        // as accessor prefix + property, with no owner symbol ID component.
        let expectedPrefix = Array(access.prefix.utf8)
        guard helperBytes.starts(with: expectedPrefix),
              Array(helperBytes.dropFirst(expectedPrefix.count)) == propertyBytes
        else { return nil }

        return .match(EnumConstructorPropertyPlaceholder(
            access: access,
            classIDBits: result.classIDBits,
            propertyName: String(decoding: propertyBytes, as: UTF8.self),
            helperName: String(decoding: helperBytes, as: UTF8.self)
        ))
    }

    /// Runs the rewrite/result-slot decision through the generated typed word
    /// binding. Type IDs are transported as their UInt32 bit patterns.
    static func enumConstructorPropertyRewritePlan(
        access: EnumConstructorPropertyAccess,
        classIsEnum: Bool,
        helperFound: Bool,
        resultExists: Bool,
        propertyTypeAvailable: Bool,
        propertyType: TypeID,
        anyType: TypeID,
        unitType: TypeID
    ) -> EnumConstructorPropertyRewritePlan? {
        guard let result = runWordBatch([EnumConstructorPropertyPlanInput(
            access: access.rawValue,
            classIsEnum: classIsEnum,
            helperFound: helperFound,
            resultExists: resultExists,
            propertyTypeAvailable: propertyTypeAvailable,
            propertyType: UInt32(bitPattern: propertyType.rawValue),
            anyType: UInt32(bitPattern: anyType.rawValue),
            unitType: UInt32(bitPattern: unitType.rawValue)
        )])?.first else { return nil }

        guard !result.useExistingResult || result.resultType == 0,
              result.rewrite || (!result.useExistingResult && result.resultType == 0)
        else { return nil }
        return EnumConstructorPropertyRewritePlan(
            rewrite: result.rewrite,
            useExistingResult: result.useExistingResult,
            resultTypeBits: result.resultType
        )
    }
}

/// Syntactic argument shape shared with `ExtensionCallApplicability.lean`.
enum LeanExtensionCallArgumentShape: UInt8 {
    case normal = 0
    case lambda = 1
    case callableRef = 2
}

/// Oracle stage shared with `ExtensionCallApplicability.lean`.
enum LeanExtensionCallOracleStage: UInt8 {
    case initial = 0
    case expectedSAM = 1
    case subtype = 2
    case conversion = 3
    case integerLiteral = 4
    case parameterSAM = 5
}

/// Host action returned by the Lean applicability policy.
enum LeanExtensionCallArgumentAction: UInt8 {
    case accept = 0
    case reject = 1
    case needExpectedSAM = 2
    case needSubtype = 3
    case needConversion = 4
    case needIntegerLiteral = 5
    case needParameterSAM = 6
}

/// Mutable host-side fact accumulator for one argument. Oracle fields are
/// filled only when Lean requests that oracle, preserving the production
/// short-circuit order and avoiding repeated type computations.
struct LeanExtensionCallArgumentFacts {
    var shape: LeanExtensionCallArgumentShape = .normal
    var mappingFound = false
    var rawTypeFound = false
    var lambdaParametersEmpty = false
    var lambdaParameterCount: UInt64 = 0
    var expectedIsFunctionType = false
    var expectedFunctionParamCount: UInt64 = 0
    var expectedSAMFunctionFound = false
    var expectedSAMFunctionParamCount: UInt64 = 0
    var expectedIsAny = false
    var expectedIsError = false
    var expectedContainsAnyTypeParam = false
    var hasActualType = false
    var actualIsError = false
    var actualIsAny = false
    var actualContainsAnyTypeParam = false
    var parameterContainsAnyTypeParam = false
    var isSpread = false
    var subtypeMatch = false
    var conversionAvailable = false
    var integerLiteralFits = false
    var actualIsFunctionType = false
    var parameterSAMFunctionFound = false

    func input(stage: LeanExtensionCallOracleStage) -> ExtensionCallArgumentApplicabilityInput {
        ExtensionCallArgumentApplicabilityInput(
            stage: stage.rawValue,
            shape: shape.rawValue,
            mappingFound: mappingFound,
            rawTypeFound: rawTypeFound,
            lambdaParametersEmpty: lambdaParametersEmpty,
            lambdaParameterCount: lambdaParameterCount,
            expectedIsFunctionType: expectedIsFunctionType,
            expectedFunctionParamCount: expectedFunctionParamCount,
            expectedSAMFunctionFound: expectedSAMFunctionFound,
            expectedSAMFunctionParamCount: expectedSAMFunctionParamCount,
            expectedIsAny: expectedIsAny,
            expectedIsError: expectedIsError,
            expectedContainsAnyTypeParam: expectedContainsAnyTypeParam,
            hasActualType: hasActualType,
            actualIsError: actualIsError,
            actualIsAny: actualIsAny,
            actualContainsAnyTypeParam: actualContainsAnyTypeParam,
            parameterContainsAnyTypeParam: parameterContainsAnyTypeParam,
            isSpread: isSpread,
            subtypeMatch: subtypeMatch,
            conversionAvailable: conversionAvailable,
            integerLiteralFits: integerLiteralFits,
            actualIsFunctionType: actualIsFunctionType,
            parameterSAMFunctionFound: parameterSAMFunctionFound
        )
    }
}

extension LeanParser {
    static func extensionCallTypeArgumentsMatch(
        hasExplicitTypeArgs: Bool,
        isConstructor: Bool,
        typeParameterCount: Int,
        classTypeParameterCount: Int,
        explicitTypeArgCount: Int
    ) -> Bool {
        guard let result = runWordBatch([ExtensionCallTypeArgumentsInput(
            hasExplicitTypeArgs: hasExplicitTypeArgs,
            isConstructor: isConstructor,
            typeParameterCount: UInt64(max(typeParameterCount, 0)),
            classTypeParameterCount: UInt64(max(classTypeParameterCount, 0)),
            explicitTypeArgCount: UInt64(max(explicitTypeArgCount, 0))
        )])?.first else {
            preconditionFailure("Lean extension-call type argument checking is unavailable")
        }
        return result.accepted
    }

    static func extensionCallArgumentAction(
        facts: LeanExtensionCallArgumentFacts,
        stage: LeanExtensionCallOracleStage
    ) -> LeanExtensionCallArgumentAction {
        guard let result = runWordBatch([facts.input(stage: stage)])?.first,
              let action = LeanExtensionCallArgumentAction(rawValue: result.action)
        else {
            preconditionFailure("Lean extension-call applicability returned an invalid action")
        }
        return action
    }
}

extension LeanParser {
    private static let externalCalleeMaxArgumentCountsEntry = featureSymbol(
        "kswiftk_lean_parser_callee_max_argument_counts", as: WordPlan.self
    )

    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let externalCalleeNamesScalarBinding: ExternalCalleeNamesScalar? = {
        ExternalCalleeNamesScalar(resolve: resolveFeatureSymbol)
    }()

    static func externalCalleePrimitiveAlias(kind: UInt8, hasValidResolvedSymbol: UInt8) -> UInt8? {
        externalCalleeNamesScalarBinding?.call(
            ExternalCalleeNamesInput(kind: kind, hasValidResolvedSymbol: hasValidResolvedSymbol)
        )?.alias
    }

    static func externalCalleeMaxArgumentCounts(_ input: [UInt64], outputCapacity: Int) -> ArraySlice<UInt64>? {
        guard let entry = externalCalleeMaxArgumentCountsEntry else { return nil }
        var output = Array(repeating: UInt64(0), count: outputCapacity)
        let written = input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                entry(inputBuffer.baseAddress!, inputBuffer.count, outputBuffer.baseAddress!, outputBuffer.count)
            }
        }
        guard written <= UInt64(outputCapacity), written.isMultiple(of: 2) else { return nil }
        return output.prefix(Int(written))
    }
}

extension LeanParser {
    private enum NestedCallExpectedTypeOperation: UInt8 {
        case refinement = 0
        case concrete = 1
    }

    enum ConcreteNestedCallExpectedTypePlan: Equatable {
        case noCandidate
        case original([TypeArg])
        case linkedHashMap([TypeArg])
        case unavailable
    }

    private struct NestedCallExpectedTypeState {
        let types: TypeSystem
        let isLinkedHashMapConstructor: () -> Bool
        var arguments: [TypeArg] = []
    }

    private typealias ReadNestedCallShape = @convention(c) (UnsafeRawPointer, UInt32) -> UInt64
    private typealias ReadNestedCallArgument = @convention(c) (UnsafeRawPointer, UInt32, Int) -> UInt64
    private typealias CheckNestedCallLinkedHashMap = @convention(c) (UnsafeRawPointer) -> UInt8
    private typealias EmitNestedCallArgument = @convention(c) (UnsafeMutableRawPointer, UInt32) -> Void
    private typealias PlanNestedCallExpectedType = @convention(c) (
        UInt8, UInt32, UInt32, UnsafeMutableRawPointer, ReadNestedCallShape, ReadNestedCallArgument,
        CheckNestedCallLinkedHashMap, EmitNestedCallArgument
    ) -> UInt64

    private static let nestedCallExpectedTypeEntry = featureSymbol(
        "kswiftk_lean_parser_nested_call_expected_type", as: PlanNestedCallExpectedType.self
    )

    private static let readNestedCallShape: ReadNestedCallShape = { rawState, rawType in
        let types = rawState.assumingMemoryBound(to: NestedCallExpectedTypeState.self).pointee.types
        let type = TypeID(rawValue: Int32(bitPattern: rawType))
        if type == types.anyType { return 1 << 32 }
        if type == types.nullableAnyType { return 2 << 32 }
        guard case let .classType(nominal) = types.kind(of: type) else { return 0 }
        return ((UInt64(nominal.args.count) + 3) << 32) | UInt64(UInt32(bitPattern: nominal.classSymbol.rawValue))
    }

    private static let readNestedCallArgument: ReadNestedCallArgument = { rawState, rawType, index in
        let types = rawState.assumingMemoryBound(to: NestedCallExpectedTypeState.self).pointee.types
        let type = TypeID(rawValue: Int32(bitPattern: rawType))
        guard case let .classType(nominal) = types.kind(of: type) else {
            preconditionFailure("Lean requested a nested call type argument from a non-nominal type")
        }
        switch nominal.args[index] {
        case .star: return 0
        case let .invariant(inner): return (1 << 32) | UInt64(UInt32(bitPattern: inner.rawValue))
        case let .out(inner): return (2 << 32) | UInt64(UInt32(bitPattern: inner.rawValue))
        case let .in(inner): return (3 << 32) | UInt64(UInt32(bitPattern: inner.rawValue))
        }
    }

    private static let checkNestedCallLinkedHashMap: CheckNestedCallLinkedHashMap = { rawState in
        rawState.assumingMemoryBound(to: NestedCallExpectedTypeState.self).pointee.isLinkedHashMapConstructor() ? 1 : 0
    }

    private static let emitNestedCallArgument: EmitNestedCallArgument = { rawState, rawType in
        let state = rawState.assumingMemoryBound(to: NestedCallExpectedTypeState.self)
        state.pointee.arguments.append(.invariant(TypeID(rawValue: Int32(bitPattern: rawType))))
    }

    static func nestedCallRefinesAnyArgument(inferred: TypeID, expected: TypeID, types: TypeSystem) -> Bool? {
        switch runNestedCallExpectedType(.refinement, original: inferred, expected: expected, types: types).code {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }

    static func concreteNestedCallExpectedTypePlan(
        original: TypeID,
        bound: TypeID,
        types: TypeSystem,
        isLinkedHashMapConstructor: () -> Bool
    ) -> ConcreteNestedCallExpectedTypePlan {
        let result = runNestedCallExpectedType(
            .concrete, original: original, expected: bound, types: types,
            isLinkedHashMapConstructor: isLinkedHashMapConstructor
        )
        switch result.code {
        case 0: return .noCandidate
        case 1: return .original(result.arguments)
        case 2: return .linkedHashMap(result.arguments)
        default: return .unavailable
        }
    }

    private static func runNestedCallExpectedType(
        _ operation: NestedCallExpectedTypeOperation,
        original: TypeID,
        expected: TypeID,
        types: TypeSystem,
        isLinkedHashMapConstructor: () -> Bool = { false }
    ) -> (code: UInt64, arguments: [TypeArg]) {
        guard let plan = nestedCallExpectedTypeEntry else { return (UInt64.max, []) }
        return withoutActuallyEscaping(isLinkedHashMapConstructor) { isLinkedHashMapConstructor in
            var state = NestedCallExpectedTypeState(types: types, isLinkedHashMapConstructor: isLinkedHashMapConstructor)
            let code = withUnsafeMutablePointer(to: &state) { pointer in
                plan(
                    operation.rawValue, UInt32(bitPattern: original.rawValue), UInt32(bitPattern: expected.rawValue),
                    pointer, readNestedCallShape, readNestedCallArgument, checkNestedCallLinkedHashMap,
                    emitNestedCallArgument
                )
            }
            return (code, state.arguments)
        }
    }
}

extension LeanParser {
    enum NestedCallTypeTag: UInt8 {
        case nothing = 1
        case error = 2
    }

    private typealias ReadTypeNode = @convention(c) (UnsafeRawPointer, UInt32) -> UInt64
    private typealias ReadTypeChild = @convention(c) (UnsafeRawPointer, UInt32, Int) -> UInt64
    private typealias ScanNestedCallType = @convention(c) (
        UnsafeRawPointer, UInt32, UInt8, UInt64, ReadTypeNode, ReadTypeChild
    ) -> UInt8

    private static let nestedCallTypeContainmentEntry = featureSymbol(
        "kswiftk_lean_parser_nested_call_type_contains", as: ScanNestedCallType.self
    )

    static func nestedCallTypeContains(_ target: NestedCallTypeTag, in root: TypeID, types: TypeSystem, depth: Int) -> Bool {
        guard let scan = nestedCallTypeContainmentEntry else {
            preconditionFailure("Lean nested-call type containment is unavailable")
        }
        let result = withUnsafePointer(to: types) { context in
            scan(
                context, UInt32(bitPattern: root.rawValue), target.rawValue, UInt64(bitPattern: Int64(depth)),
                { context, rawType in
                    let types = context.assumingMemoryBound(to: TypeSystem.self).pointee
                    return LeanParser.nestedCallTypeNode(TypeID(rawValue: Int32(bitPattern: rawType)), types: types)
                },
                { context, rawType, index in
                    let types = context.assumingMemoryBound(to: TypeSystem.self).pointee
                    let type = TypeID(rawValue: Int32(bitPattern: rawType))
                    guard let child = LeanParser.nestedCallTypeChild(type, at: index, types: types) else {
                        return UInt64.max
                    }
                    return UInt64(UInt32(bitPattern: child.rawValue))
                }
            )
        }
        switch result {
        case 0: return false
        case 1: return true
        default: preconditionFailure("Lean nested-call type containment failed")
        }
    }

    private static func nestedCallTypeNode(_ type: TypeID, types: TypeSystem) -> UInt64 {
        if type == types.errorType {
            return UInt64(NestedCallTypeTag.error.rawValue)
        }
        // The low two bits encode the tag and the remaining bits encode the number of child slots.
        switch types.kind(of: type) {
        case .nothing:
            return UInt64(NestedCallTypeTag.nothing.rawValue)
        case let .classType(classType):
            return UInt64(classType.args.count) << 2
        case let .intersection(parts):
            return UInt64(parts.count) << 2
        case let .functionType(functionType):
            return UInt64(functionType.params.count + 1) << 2
        default:
            return 0
        }
    }

    private static func nestedCallTypeChild(_ type: TypeID, at index: Int, types: TypeSystem) -> TypeID? {
        switch types.kind(of: type) {
        case let .classType(classType):
            switch classType.args[index] {
            case let .invariant(inner), let .out(inner), let .in(inner): return inner
            case .star: return nil
            }
        case let .intersection(parts):
            return parts[index]
        case let .functionType(functionType):
            return index == functionType.params.count ? functionType.returnType : functionType.params[index]
        default:
            preconditionFailure("Lean requested a child of a leaf type")
        }
    }
}

extension LeanParser {
    /// Cached per-feature resolution of the generated scalar binding: a
    /// missing symbol disables only this feature.
    private static let safeMemberCallScalarBinding: SafeMemberCallScalar? = {
        SafeMemberCallScalar(resolve: resolveFeatureSymbol)
    }()

    static func safeMemberCallStrategy(
        lateinitForm: Bool, scopeFunction: Bool, noArgs: Bool, constCallee: Bool, receiverNonNullable: Bool
    ) -> LeanBindings.SafeCallStrategy? {
        safeMemberCallScalarBinding?.call(
            SafeMemberCallInput(
                lateinitForm: lateinitForm, scopeFunction: scopeFunction, noArgs: noArgs,
                constCallee: constCallee, receiverNonNullable: receiverNonNullable
            )
        )?.strategy
    }
}

// MARK: - ExplicitImportTier

enum LeanExplicitImportTierPhase: UInt64 {
    case structural = 0
    case applicability = 1
    case finalSelection = 2
}

struct LeanExplicitImportTierImportFact: Equatable {
    let path: [UInt64]
    let aliasName: UInt64?
    let isWildcard: Bool
}

struct LeanExplicitImportTierCandidateFact: Equatable {
    let fqName: [UInt64]
    let isTopLevelNonExtensionFunction: Bool
    var functionalLiteralFit: Bool
    var probeViable: Bool
}

struct LeanExplicitImportTierFacts: Equatable {
    let packagePath: [UInt64]
    let calleeName: UInt64?
    let hasApplicableImplicitMembers: Bool
    let hasFunctionalLiteralArgs: Bool
    let imports: [LeanExplicitImportTierImportFact]
    var candidates: [LeanExplicitImportTierCandidateFact]
}

enum LeanExplicitImportTierSelection: Equatable {
    case fallback
    case candidates([Int])
}

extension LeanParser {
    private static func appendExplicitImportTierPath(_ path: [UInt64], to words: inout [UInt64]) {
        words.append(UInt64(path.count))
        words.append(contentsOf: path)
    }

    static func encodeExplicitImportTierFacts(_ facts: LeanExplicitImportTierFacts) -> [UInt64] {
        var flags: UInt64 = 0
        if facts.calleeName != nil { flags |= 1 }
        if facts.hasApplicableImplicitMembers { flags |= 2 }
        if facts.hasFunctionalLiteralArgs { flags |= 4 }

        var words: [UInt64] = [1, flags, facts.calleeName ?? 0]
        appendExplicitImportTierPath(facts.packagePath, to: &words)
        words.append(UInt64(facts.imports.count))
        for importFact in facts.imports {
            var importFlags: UInt64 = 0
            if importFact.isWildcard { importFlags |= 1 }
            if importFact.aliasName != nil { importFlags |= 2 }
            words.append(importFlags)
            words.append(importFact.aliasName ?? 0)
            appendExplicitImportTierPath(importFact.path, to: &words)
        }
        words.append(UInt64(facts.candidates.count))
        for candidate in facts.candidates {
            var candidateFlags: UInt64 = 0
            if candidate.isTopLevelNonExtensionFunction { candidateFlags |= 1 }
            if candidate.functionalLiteralFit { candidateFlags |= 2 }
            if candidate.probeViable { candidateFlags |= 4 }
            words.append(candidateFlags)
            appendExplicitImportTierPath(candidate.fqName, to: &words)
        }
        return words
    }

    /// Runs one phase of the pure Lean explicit-import tier selection. A nil
    /// result means the typed bridge or its output contract is unavailable;
    /// `.fallback` is a valid Lean decision to keep the ordinary overload set.
    static func explicitImportTierSelection(
        facts: LeanExplicitImportTierFacts,
        phase: LeanExplicitImportTierPhase
    ) -> LeanExplicitImportTierSelection? {
        guard let result = runScan(
            ExplicitImportTierInput(
                words: encodeExplicitImportTierFacts(facts),
                phase: phase.rawValue
            ),
            capacityBoost: facts.candidates.count + 2
        ), let status = result.words.first else { return nil }

        switch status {
        case 0:
            guard result.words.count == 1 else { return nil }
            return .fallback
        case 1:
            let words = result.words.dropFirst()
            guard !words.isEmpty else { return nil }
            var indices: [Int] = []
            indices.reserveCapacity(words.count)
            var previous = -1
            for word in words {
                guard word <= UInt64(Int.max) else { return nil }
                let index = Int(word)
                guard index > previous, index < facts.candidates.count else { return nil }
                indices.append(index)
                previous = index
            }
            return .candidates(indices)
        default:
            return nil
        }
    }
}

// MARK: - RegularMemberCandidatePlan

extension LeanParser {
    static func regularMemberCandidatePlan(words: [UInt64]) -> [UInt64]? {
        runScan(RegularMemberCandidatePlanInput(words: words))?.candidateIndices
    }
}

// MARK: - StaticMethodTier

enum LeanStaticMethodLookupTier: UInt64 {
    case qualified = 0
    case shortName = 1
}

enum LeanStaticMethodVisibilityOutcome: UInt64 {
    case elided = 0
    case visible = 1
    case invisible = 2
}

/// Transport facts for one raw lookup result. Swift hydrates only the facts
/// needed by the bridge; Lean composes them into the static-method predicate.
struct LeanStaticMethodCandidateFacts: Equatable {
    let symbolPresent: Bool
    let isFunction: Bool
    let parentPresent: Bool
    let parent: UInt64
    let hasSignature: Bool
    let receiverTypeAbsent: Bool
}

enum LeanStaticMethodCandidatePlan: Equatable {
    case candidates([Int])
    case shortNameFallback
    case noCandidates
}

enum LeanStaticMethodVisibilityPlan: Equatable {
    case fallThrough
    case diagnoseInvisible(Int)
    case resolveVisible([Int])
}

extension LeanParser {
    /// Sign-extended raw symbol transport. Equality is the only operation Lean
    /// performs on these words, so negative synthetic IDs round-trip exactly.
    static func staticMethodSymbolWord(_ symbol: SymbolID) -> UInt64 {
        UInt64(bitPattern: Int64(symbol.rawValue))
    }

    private static func encodeStaticMethodCandidates(
        tier: LeanStaticMethodLookupTier,
        owner: UInt64,
        candidates: [LeanStaticMethodCandidateFacts]
    ) -> [UInt64] {
        var tokens: [UInt64] = [tier.rawValue, owner, UInt64(candidates.count)]
        for candidate in candidates {
            tokens.append(candidate.symbolPresent ? 1 : 0)
            tokens.append(candidate.isFunction ? 1 : 0)
            tokens.append(candidate.parentPresent ? 1 : 0)
            tokens.append(candidate.parent)
            tokens.append(candidate.hasSignature ? 1 : 0)
            tokens.append(candidate.receiverTypeAbsent ? 1 : 0)
        }
        return tokens
    }

    private static func decodeIncreasingIndices(
        _ words: ArraySlice<UInt64>, upperBound: Int
    ) -> [Int]? {
        var indices: [Int] = []
        indices.reserveCapacity(words.count)
        var previous = -1
        for word in words {
            guard word <= UInt64(Int.max) else { return nil }
            let index = Int(word)
            guard index > previous, index < upperBound else { return nil }
            indices.append(index)
            previous = index
        }
        return indices
    }

    private static func decodeStaticMethodCandidatePlan(
        _ words: [UInt64], tier: LeanStaticMethodLookupTier, candidateCount: Int
    ) -> LeanStaticMethodCandidatePlan? {
        guard let tag = words.first else { return nil }
        switch tag {
        case 1:
            guard words.count >= 2, words[1] <= UInt64(Int.max) else { return nil }
            let count = Int(words[1])
            guard count == words.count - 2 else { return nil }
            guard let indices = decodeIncreasingIndices(words.dropFirst(2), upperBound: candidateCount) else {
                return nil
            }
            return .candidates(indices)
        case 2:
            guard tier == .qualified, words.count == 1 else { return nil }
            return .shortNameFallback
        case 3:
            guard tier == .shortName, words.count == 1 else { return nil }
            return .noCandidates
        default:
            return nil
        }
    }

    /// Runs the static-method candidate and lookup-tier plan. Nil means the
    /// typed bridge or its output contract is unavailable; `.shortNameFallback`
    /// is a valid Lean decision and must trigger the legacy lazy lookup.
    static func staticMethodCandidatePlan(
        tier: LeanStaticMethodLookupTier,
        owner: UInt64,
        candidates: [LeanStaticMethodCandidateFacts]
    ) -> LeanStaticMethodCandidatePlan? {
        guard let result = runScan(
            StaticMethodTierInput(
                tokens: encodeStaticMethodCandidates(tier: tier, owner: owner, candidates: candidates),
                phase: 0
            ),
            capacityBoost: candidates.count + 4
        ), result.valid == 1 else { return nil }
        return decodeStaticMethodCandidatePlan(result.words, tier: tier, candidateCount: candidates.count)
    }

    private static func decodeStaticMethodVisibilityPlan(
        _ words: [UInt64], outcomeCount: Int
    ) -> LeanStaticMethodVisibilityPlan? {
        guard let tag = words.first else { return nil }
        switch tag {
        case 0:
            guard words.count == 1 else { return nil }
            return .fallThrough
        case 1:
            guard words.count == 2, words[1] <= UInt64(Int.max) else { return nil }
            let index = Int(words[1])
            guard index < outcomeCount else { return nil }
            return .diagnoseInvisible(index)
        case 2:
            guard words.count >= 2, words[1] <= UInt64(Int.max) else { return nil }
            let count = Int(words[1])
            guard count > 0, count == words.count - 2 else { return nil }
            guard let indices = decodeIncreasingIndices(words.dropFirst(2), upperBound: outcomeCount) else {
                return nil
            }
            return .resolveVisible(indices)
        default:
            return nil
        }
    }

    /// Runs the visibility ordering plan for one already selected static tier.
    /// The host visibility checker remains authoritative for accessibility;
    /// Lean orders the resulting visible, invisible, and elided facts.
    static func staticMethodVisibilityPlan(
        outcomes: [LeanStaticMethodVisibilityOutcome]
    ) -> LeanStaticMethodVisibilityPlan? {
        var tokens: [UInt64] = [UInt64(outcomes.count)]
        tokens.append(contentsOf: outcomes.map(\.rawValue))
        guard let result = runScan(
            StaticMethodTierInput(tokens: tokens, phase: 1),
            capacityBoost: outcomes.count + 4
        ), result.valid == 1 else { return nil }
        return decodeStaticMethodVisibilityPlan(result.words, outcomeCount: outcomes.count)
    }
}

// MARK: - MemberReceiverSupport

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

// MARK: - SpecialBuiltinBarrierDefault

extension LeanParser {
    static func specialBuiltinBarrierDefault(owner: String, name: String, arity: Int) -> KIRSpecialBuiltinBarrierDefault? {
        var bytes = Array(owner.precomposedStringWithCanonicalMapping.utf8)
        let ownerByteCount = bytes.count
        bytes.append(contentsOf: name.precomposedStringWithCanonicalMapping.utf8)
        let result = requireLeanResult(runScan(SpecialBuiltinBarrierDefaultInput(
            bytes: bytes,
            ownerByteCount: UInt64(ownerByteCount),
            arity: UInt64(arity)
        )))
        switch result.tag {
        case 0: return nil
        case 1: return .booleanFalse
        case 2: return .indexNegativeOne
        case 3: return .nullValue
        default: preconditionFailure("Lean returned an invalid special builtin barrier default")
        }
    }
}

// MARK: - QualifiedThisBinding

extension LeanParser {
    private static let qualifiedThisBindingScalar = QualifiedThisBindingScalar(resolve: resolveFeatureSymbol)

    static func qualifiedThisBinding(
        receiverParameter: SymbolID?,
        extensionReceiver: SymbolID?,
        objectSingleton: SymbolID?,
        localReceiver: SymbolID?
    ) -> (symbol: SymbolID?, useLocalType: Bool)? {
        func encode(_ symbol: SymbolID?) -> UInt64 {
            symbol.map { UInt64(UInt32(bitPattern: $0.rawValue)) } ?? UInt64.max
        }

        guard let result = qualifiedThisBindingScalar?.call(QualifiedThisBindingInput(
            receiverParameter: encode(receiverParameter),
            extensionReceiver: encode(extensionReceiver),
            objectSingleton: encode(objectSingleton),
            localReceiver: encode(localReceiver)
        )) else {
            return nil
        }
        let symbol = result.hasSymbol == 0 ? nil : SymbolID(rawValue: Int32(bitPattern: result.symbol))
        return (symbol, result.useLocalType != 0)
    }
}
