import Foundation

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

    static func externalCalleePrimitiveAlias(
        kind: LeanBindings.ExternalCalleeNames.CalleeKind,
        hasValidResolvedSymbol: Bool
    ) -> LeanBindings.ExternalCalleeNames.PrimitiveAlias? {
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
