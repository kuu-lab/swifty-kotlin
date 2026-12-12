import Foundation

extension LeanParser {
    static func anonymousFunctionStart(_ input: [UInt64]) -> Bool? {
        guard !input.isEmpty else { return nil }
        guard let result = runScan(AnonymousFunctionStartInput(tokens: Array(input.dropFirst()))) else { return nil }
        return result.accepted
    }
}

extension LeanParser {
    enum ExpectActualFunctionSignatureCheck: UInt8 {
        case parameterCount = 0
        case suspend = 1
        case vararg = 2
        case reified = 3
        case classTypeParameterCount = 4
        case ownerTypeParameters = 5
        case bindTypeParameter = 6
        case firstUpperBounds = 7
        case allUpperBounds = 8
        case receiver = 9
        case parameters = 10
        case returnType = 11
    }

    private typealias SignatureQuery = @convention(c) (UnsafeMutableRawPointer, UInt8, Int) -> UInt8
    private typealias MatchFunctionSignature = @convention(c) (
        UnsafeMutableRawPointer, SignatureQuery, Int, Int, UInt8
    ) -> UInt8

    private static let matchFunctionSignatureEntry = featureSymbol(
        "kswiftk_lean_parser_match_expect_actual_function_signature", as: MatchFunctionSignature.self
    )

    private final class FunctionSignatureQueryState {
        let query: (ExpectActualFunctionSignatureCheck, Int) -> Bool

        init(_ query: @escaping (ExpectActualFunctionSignatureCheck, Int) -> Bool) {
            self.query = query
        }
    }

    private static let functionSignatureQuery: SignatureQuery = { state, rawCheck, index in
        guard let check = ExpectActualFunctionSignatureCheck(rawValue: rawCheck) else {
            preconditionFailure("Lean requested an invalid expect/actual function signature check")
        }
        let state = Unmanaged<FunctionSignatureQueryState>.fromOpaque(state).takeUnretainedValue()
        return state.query(check, index) ? 1 : 0
    }

    static func matchExpectActualFunctionSignature(
        expectTypeParameterCount: Int,
        actualTypeParameterCount: Int,
        deferReturnType: Bool,
        query: (ExpectActualFunctionSignatureCheck, Int) -> Bool
    ) -> Bool {
        guard let match = matchFunctionSignatureEntry else {
            preconditionFailure("Lean expect/actual function signature matching is unavailable")
        }
        return withoutActuallyEscaping(query) { query in
            let state = FunctionSignatureQueryState(query)
            let result = withExtendedLifetime(state) {
                match(
                    Unmanaged.passUnretained(state).toOpaque(), functionSignatureQuery,
                    expectTypeParameterCount, actualTypeParameterCount, deferReturnType ? 1 : 0
                )
            }
            switch result {
            case 0: return false
            case 1: return true
            default: preconditionFailure("Lean returned an invalid expect/actual function signature decision")
            }
        }
    }
}

extension LeanParser {
    enum FunctionCallableSite: UInt8 {
        case boundValue = 0
        case memberProperty = 1
        case extensionProperty = 2
    }

    enum FunctionCallableArgumentEvidence {
        case incompatible
        case typeParameter
        case subtype
        case signedIntegerLiteral(Int64, parameter: PrimitiveType)
        case unsignedIntegerLiteral(UInt64, parameter: PrimitiveType)
        case compatibleCallableReference
        case acceptsUnknownLambdaArity
        case lambdaArity(actual: Int, expected: Int)
    }

    private typealias FunctionCallableDispatchMatch = @convention(c) (UnsafeRawPointer) -> UInt8
    private typealias FunctionCallableArgumentProbe = @convention(c) (
        UnsafeRawPointer, UInt64, UInt8, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> UInt8
    private typealias FunctionCallableShapeEntry = @convention(c) (
        UnsafeRawPointer, FunctionCallableDispatchMatch, FunctionCallableArgumentProbe,
        UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt64, UInt64, UInt64
    ) -> UInt64
    private typealias FunctionCallableShapeQueries = (
        dispatchMatches: () -> Bool,
        argument: (Int, Bool) -> FunctionCallableArgumentEvidence
    )

    private static let functionCallableShapeEntry = featureSymbol(
        "kswiftk_lean_parser_function_callable_shape_accepts", as: FunctionCallableShapeEntry.self
    )

    static func functionCallableAcceptsArgumentShape(
        site: FunctionCallableSite, hasReceiver: Bool, isNonNull: Bool,
        hasTypeArguments: Bool, hasLabels: Bool, hasSpread: Bool,
        parameterCount: Int, inferredCount: Int, argumentCount: Int,
        dispatchMatches: () -> Bool,
        argument: (Int, Bool) -> FunctionCallableArgumentEvidence
    ) -> Bool {
        let entry = requireLeanResult(functionCallableShapeEntry)
        let result = withoutActuallyEscaping(dispatchMatches) { dispatchMatches in
            withoutActuallyEscaping(argument) { argument in
                let queries: FunctionCallableShapeQueries = (dispatchMatches, argument)
                return withUnsafePointer(to: queries) { context in
                    entry(context, { context in
                        let queries = context.assumingMemoryBound(to: FunctionCallableShapeQueries.self).pointee
                        return queries.dispatchMatches() ? 1 : 0
                    }, { context, index, receiverIsExplicit, first, second in
                        let queries = context.assumingMemoryBound(to: FunctionCallableShapeQueries.self).pointee
                        switch queries.argument(Int(index), receiverIsExplicit != 0) {
                        case .incompatible: return 0
                        case .typeParameter: return 1
                        case .subtype: return 2

                        case let .signedIntegerLiteral(value, parameter):
                            first.pointee = UInt64(bitPattern: value)
                            second.pointee = LeanParser.functionCallableIntegerParameterCode(parameter)
                            return 3
                        case let .unsignedIntegerLiteral(value, parameter):
                            first.pointee = value
                            second.pointee = LeanParser.functionCallableIntegerParameterCode(parameter)
                            return 7
                        case .compatibleCallableReference: return 4
                        case .acceptsUnknownLambdaArity: return 5
                        case let .lambdaArity(actualArity, expectedArity):
                            first.pointee = UInt64(actualArity)
                            second.pointee = UInt64(expectedArity)
                            return 6
                        }
                    }, site.rawValue, hasReceiver ? 1 : 0, isNonNull ? 1 : 0, hasTypeArguments ? 1 : 0,
                    hasLabels ? 1 : 0, hasSpread ? 1 : 0, UInt64(parameterCount), UInt64(inferredCount), UInt64(argumentCount))
                }
            }
        }
        return requireLeanResult(result <= 1 ? result == 1 : nil)
    }

    private static func functionCallableIntegerParameterCode(_ parameter: PrimitiveType) -> UInt64 {
        switch parameter {
        case .byte: 1
        case .short: 2
        case .long: 3
        case .ubyte: 4
        case .ushort: 5
        case .ulong: 6
        default: 0
        }
    }
}

extension LeanParser {
    struct FunctionTypeCallableReceiverScan {
        let matched: Bool
        let closeIndex: Int
    }

    private static let functionTypeCallableReceiverEntry = featureSymbol(
        "kswiftk_lean_parser_function_type_callable_receiver", as: FunctionTypeCallableReceiverPlan.self
    )

    private typealias FunctionTypeCallableReceiverPlan = @convention(c) (
        UnsafePointer<UInt64>, Int, UnsafeMutablePointer<UInt64>, Int
    ) -> UInt64

    private static func functionTypeCallableReceiverWord(_ kind: TokenKind) -> UInt64 {
        switch kind {
        case .symbol(.lParen): return 1
        case .symbol(.rParen): return 2
        case .symbol(.lBrace): return 4
        case .symbol(.rBrace): return 8
        case .symbol(.lessThan): return 16
        case .symbol(.greaterThan): return 32
        case .symbol(.arrow): return 64
        case .symbol(.question): return 128
        case .symbol(.doubleColon): return 256
        default: return 0
        }
    }

    /// Runs the Lean function-type callable-reference receiver lookahead.
    /// Input is the token suffix beginning at the candidate receiver start.
    static func functionTypeCallableReceiverScan(
        tokenKinds: some Sequence<TokenKind>
    ) -> FunctionTypeCallableReceiverScan? {
        let tokens = tokenKinds.map(functionTypeCallableReceiverWord)
        guard let result = runScan(FunctionTypeCallableReceiverInput(tokens: tokens)),
              result.closeIndex <= UInt64(Int.max)
        else { return nil }
        return FunctionTypeCallableReceiverScan(matched: result.matched, closeIndex: Int(result.closeIndex))
    }
}

extension LeanParser {
    /// Operation codes this feature passes to the shared `lookahead` entry point.
    private enum FunctionTypeHeaderOperation: UInt8 {
        case functionTypePrefix = 53
        case functionTypeParens
        case functionTypeNullableSuffix
        case receiverFunctionTypeDelimiter
    }

    /// Token code the Lean function-type header scan expects for a `suspend` modifier.
    private static let suspendModifierTokenCode: UInt32 = 91

    private static let readFunctionTypeHeaderToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return switch tokens[index].kind {
        case .keyword(.suspend): suspendModifierTokenCode
        case let .softKeyword(keyword) where keyword.rawValue == "suspend": suspendModifierTokenCode
        default: tokenCode(tokens[index].kind).rawValue
        }
    }

    enum FunctionTypePrefixKind: UInt {
        case none, parenthesized, receiver, annotation
    }

    struct FunctionTypePrefixPlan: Equatable {
        let kind: FunctionTypePrefixKind
        let bodyStart: Int
        let contextParameterRange: Range<Int>?
        let isSuspend: Bool
    }

    enum FunctionTypeParenHeader: Equatable {
        case notOpen
        case unterminated
        case grouped(closeParen: Int)
        case function(closeParen: Int)
    }

    struct ReceiverFunctionTypeDelimiter: Equatable {
        let parenStart: Int
        let nullable: Bool
    }

    private static func functionTypeHeaderLookahead(
        _ tokens: [Token], from start: Int, operation: FunctionTypeHeaderOperation, diagnostics: DiagnosticEngine?
    ) -> UInt? {
        let range = tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : tokens.last?.rangeIfAvailable
        guard start >= 0, start <= tokens.count, let bindings else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                bindings.lookahead(
                    UnsafeMutableRawPointer(mutating: state), readFunctionTypeHeaderToken,
                    buffer.count, start, operation.rawValue, 0
                )
            }
        }
        guard result != 0, result != UInt.max else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return result
    }

    static func functionTypePrefix(
        in tokens: [Token], from start: Int, diagnostics: DiagnosticEngine?
    ) -> FunctionTypePrefixPlan? {
        guard let encoded = functionTypeHeaderLookahead(
            tokens, from: start, operation: .functionTypePrefix, diagnostics: diagnostics
        ) else { return nil }
        let raw = encoded - 1
        let bodyStart = raw >> 5
        let flags = (raw >> 2) & 7
        guard let startIndex = Int(exactly: bodyStart), startIndex <= tokens.count,
              let kind = FunctionTypePrefixKind(rawValue: raw & 3)
        else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : nil)
            return nil
        }

        let hasContext = flags & 1 != 0
        let leadingSuspend = flags & 2 != 0
        let trailingSuspend = flags & 4 != 0
        let contextParameterRange: Range<Int>?
        if hasContext {
            let contextStart = start + (leadingSuspend ? 1 : 0)
            let closeParen = startIndex - (trailingSuspend ? 2 : 1)
            guard contextStart >= 0, contextStart + 1 < tokens.count,
                  closeParen >= contextStart + 2, tokens.indices.contains(closeParen),
                  case .softKeyword(.context) = tokens[contextStart].kind,
                  tokens[contextStart + 1].kind == .symbol(.lParen),
                  tokens[closeParen].kind == .symbol(.rParen)
            else {
                reportUnavailable(diagnostics, at: tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : nil)
                return nil
            }
            contextParameterRange = (contextStart + 2) ..< closeParen
        } else {
            contextParameterRange = nil
        }

        return FunctionTypePrefixPlan(
            kind: kind,
            bodyStart: startIndex,
            contextParameterRange: contextParameterRange,
            isSuspend: leadingSuspend || trailingSuspend
        )
    }

    static func functionTypeParenHeader(
        in tokens: [Token], from start: Int, diagnostics: DiagnosticEngine?
    ) -> FunctionTypeParenHeader? {
        guard let encoded = functionTypeHeaderLookahead(
            tokens, from: start, operation: .functionTypeParens, diagnostics: diagnostics
        ) else { return nil }
        let raw = encoded - 1
        switch raw {
        case 0:
            return .notOpen
        case 1:
            return .unterminated
        default:
            let closeValue = (raw >> 1) - 1
            guard let closeParen = Int(exactly: closeValue), tokens.indices.contains(closeParen),
                  tokens.indices.contains(start), closeParen >= start,
                  tokens[start].kind == .symbol(.lParen), tokens[closeParen].kind == .symbol(.rParen)
            else {
                reportUnavailable(diagnostics, at: tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : nil)
                return nil
            }
            let isFunction = raw & 1 == 1
            let hasArrow = closeParen + 1 < tokens.count && tokens[closeParen + 1].kind == .symbol(.arrow)
            guard isFunction == hasArrow else {
                reportUnavailable(diagnostics, at: tokens[start].rangeIfAvailable)
                return nil
            }
            return isFunction ? .function(closeParen: closeParen) : .grouped(closeParen: closeParen)
        }
    }

    static func functionTypeNullableSuffixEnd(
        in tokens: [Token], from start: Int, diagnostics: DiagnosticEngine?
    ) -> Int? {
        guard let encoded = functionTypeHeaderLookahead(
            tokens, from: start, operation: .functionTypeNullableSuffix, diagnostics: diagnostics
        ) else { return nil }
        let end = encoded - 1
        guard let index = Int(exactly: end), start <= index, index <= tokens.count else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(start) ? tokens[start].rangeIfAvailable : nil)
            return nil
        }
        return index
    }

    static func receiverFunctionTypeDelimiter(
        in tokens: [Token], from receiverEnd: Int, diagnostics: DiagnosticEngine?
    ) -> ReceiverFunctionTypeDelimiter? {
        guard let encoded = functionTypeHeaderLookahead(
            tokens, from: receiverEnd, operation: .receiverFunctionTypeDelimiter, diagnostics: diagnostics
        ) else { return nil }
        let raw = encoded - 1
        guard raw != 0 else { return nil }
        let parenValue = raw >> 1
        guard let parenStart = Int(exactly: parenValue), tokens.indices.contains(parenStart),
              parenStart > receiverEnd, tokens[parenStart].kind == .symbol(.lParen)
        else {
            reportUnavailable(diagnostics, at: tokens.indices.contains(receiverEnd) ? tokens[receiverEnd].rangeIfAvailable : nil)
            return nil
        }
        return ReceiverFunctionTypeDelimiter(parenStart: parenStart, nullable: raw & 1 != 0)
    }

}

extension LeanParser {
    enum FunctionValueSamQuery: Equatable {
        case samFunction(TypeID)
        case withParameterNullability(function: TypeID, parameter: TypeID)
        case expressionType
        case isFunction(TypeID)
        case hasWitness(source: TypeID, target: TypeID)
        case namedCallCandidateCount
        case candidateReturnsFunction(Int)
        case wasSamConverted
        case isClass(TypeID)
        case isLambda
        case underlyingFunction
        case mappedParameter
        case isClassWhenNonNullable(TypeID)
        case isSubtype(source: TypeID, target: TypeID)

        fileprivate init(code: UInt8, first: UInt64, second: UInt64) {
            switch code {
            case 0: self = .samFunction(decodeSamType(first))
            case 1: self = .withParameterNullability(function: decodeSamType(first), parameter: decodeSamType(second))
            case 2: self = .expressionType
            case 3: self = .isFunction(decodeSamType(first))
            case 4: self = .hasWitness(source: decodeSamType(first), target: decodeSamType(second))
            case 5: self = .namedCallCandidateCount
            case 6: self = .candidateReturnsFunction(Int(first))
            case 7: self = .wasSamConverted
            case 8: self = .isClass(decodeSamType(first))
            case 9: self = .isLambda
            case 10: self = .underlyingFunction
            case 11: self = .mappedParameter
            case 12: self = .isClassWhenNonNullable(decodeSamType(first))
            case 13: self = .isSubtype(source: decodeSamType(first), target: decodeSamType(second))
            default: preconditionFailure("Invalid Lean function-value SAM query")
            }
        }
    }

    enum FunctionValueSamAnswer {
        case type(TypeID?)
        case flag(Bool)
        case count(Int)

        fileprivate var word: UInt64 {
            switch self {
            case let .type(type): type.map(encodeSamType) ?? 0
            case let .flag(flag): flag ? 1 : 0
            case let .count(count): UInt64(count)
            }
        }
    }

    struct FunctionValueSamBinding: Equatable {
        let function: TypeID
        let interface: TypeID
        let rebindExpression: Bool
    }

    typealias FunctionValueSamFacts = (FunctionValueSamQuery) -> FunctionValueSamAnswer

    private typealias SamQueryCallback = @convention(c) (UnsafeRawPointer, UInt8, UInt64, UInt64) -> UInt64
    private typealias SamPlan = @convention(c) (
        UInt8, UInt64, UnsafeRawPointer, SamQueryCallback, UnsafeMutablePointer<UInt64>, UnsafeMutablePointer<UInt64>
    ) -> UInt64

    private static let functionValueSamPlan = featureSymbol(
        "kswiftk_lean_parser_function_value_sam_plan_v1",
        as: SamPlan.self
    )

    static func functionValueSamExpectedType(_ parameter: TypeID, query: FunctionValueSamFacts) -> TypeID {
        let result = runFunctionValueSamPlan(operation: 0, input: encodeSamType(parameter), query: query)
        return decodeSamType(result.tag)
    }

    static func resolvedFunctionValueSamBinding(isSpread: Bool, query: FunctionValueSamFacts) -> FunctionValueSamBinding? {
        let result = runFunctionValueSamPlan(operation: 1, input: isSpread ? 1 : 0, query: query)
        switch result.tag {
        case 0:
            return nil
        case 1, 2:
            return FunctionValueSamBinding(
                function: decodeSamType(result.function),
                interface: decodeSamType(result.interface),
                rebindExpression: result.tag == 2
            )
        default:
            preconditionFailure("Invalid Lean function-value SAM binding")
        }
    }

    private static func runFunctionValueSamPlan(
        operation: UInt8,
        input: UInt64,
        query: FunctionValueSamFacts
    ) -> (tag: UInt64, function: UInt64, interface: UInt64) {
        let plan = requireLeanResult(functionValueSamPlan)
        var function: UInt64 = 0
        var interface: UInt64 = 0
        let tag = withoutActuallyEscaping(query) { scopedQuery in
            withUnsafePointer(to: scopedQuery) { pointer in
                plan(operation, input, pointer, { context, code, first, second in
                    let facts = context.assumingMemoryBound(to: FunctionValueSamFacts.self).pointee
                    return facts(FunctionValueSamQuery(code: code, first: first, second: second)).word
                }, &function, &interface)
            }
        }
        precondition(tag != UInt64.max, "Lean function-value SAM planning failed")
        return (tag, function, interface)
    }

    private static func encodeSamType(_ type: TypeID) -> UInt64 {
        UInt64(UInt32(bitPattern: type.rawValue)) + 1
    }

    private static func decodeSamType(_ word: UInt64) -> TypeID {
        precondition(word > 0 && word <= UInt64(UInt32.max) + 1, "Invalid Lean function-value SAM type")
        return TypeID(rawValue: Int32(bitPattern: UInt32(word - 1)))
    }
}

extension LeanParser {
    enum InferredFunctionReturnStartAction: UInt8 {
        case skip = 0
        case eager = 1
    }

    enum InferredFunctionReturnProbeAction: UInt8 {
        case keep = 0
        case rollback = 1
    }

    enum InferredFunctionReturnRecursionAction: UInt8 {
        case inactive = 0
        case deferOnly = 1
        case deferAndDiagnose = 2
    }

    private static let inferredFunctionReturnStartBinding =
        InferredFunctionReturnStartScalar(resolve: resolveFeatureSymbol)
    private static let inferredFunctionReturnProbeBinding =
        InferredFunctionReturnProbeScalar(resolve: resolveFeatureSymbol)
    private static let inferredFunctionReturnRecursionBinding =
        InferredFunctionReturnRecursionScalar(resolve: resolveFeatureSymbol)

    static func inferredFunctionReturnStart(
        isRegistered: Bool,
        isChecked: Bool,
        isChecking: Bool,
        isDeferred: Bool
    ) -> InferredFunctionReturnStartAction {
        let result = requireLeanResult(inferredFunctionReturnStartBinding?.call(InferredFunctionReturnStartInput(
            isRegistered: isRegistered ? 1 : 0,
            isChecked: isChecked ? 1 : 0,
            isChecking: isChecking ? 1 : 0,
            isDeferred: isDeferred ? 1 : 0
        )))
        return requireLeanResult(InferredFunctionReturnStartAction(rawValue: result.action))
    }

    static func inferredFunctionReturnProbe(
        hasError: Bool,
        hasRecursiveError: Bool
    ) -> InferredFunctionReturnProbeAction {
        let result = requireLeanResult(inferredFunctionReturnProbeBinding?.call(InferredFunctionReturnProbeInput(
            hasError: hasError ? 1 : 0,
            hasRecursiveError: hasRecursiveError ? 1 : 0
        )))
        return requireLeanResult(InferredFunctionReturnProbeAction(rawValue: result.action))
    }

    static func inferredFunctionReturnRecursion(
        isRegistered: Bool,
        isChecking: Bool,
        hasDuplicateDiagnostic: Bool
    ) -> InferredFunctionReturnRecursionAction {
        let result = requireLeanResult(inferredFunctionReturnRecursionBinding?.call(InferredFunctionReturnRecursionInput(
            isRegistered: isRegistered ? 1 : 0,
            isChecking: isChecking ? 1 : 0,
            hasDuplicateDiagnostic: hasDuplicateDiagnostic ? 1 : 0
        )))
        return requireLeanResult(InferredFunctionReturnRecursionAction(rawValue: result.action))
    }
}

extension LeanParser {
    static func labeledLambdaBindsToPostfixExpression(
        tokens: [Token],
        diagnostics: DiagnosticEngine?
    ) -> Bool {
        var input = [UInt64(tokens.count)]
        input.reserveCapacity(tokens.count + 1)
        for token in tokens {
            var word = UInt64(tokenCode(token.kind).rawValue)
            if token.kind == .symbol(.plusPlus) { word = 1001 }
            if token.kind == .symbol(.minusMinus) { word = 1002 }
            input.append(word)
        }
        guard let result = runScan(LabeledLambdaBindingInput(words: input)), result.valid != 0 else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return false
        }
        return result.binds != 0
    }
}

extension LeanParser {
    private typealias LambdaArrowPrefixValid = @convention(c) (UnsafeMutableRawPointer, Int) -> UInt8
    private typealias LambdaArrowSelection = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, LambdaArrowPrefixValid, Int
    ) -> UInt64

    private static let lambdaArrowSelectionEntry = featureSymbol(
        "kswiftk_lean_parser_lambda_arrow_selection", as: LambdaArrowSelection.self
    )

    private final class LambdaArrowScanState {
        let tokens: [Token]
        let isPrefixWellFormed: (ArraySlice<Token>) -> Bool

        init(tokens: [Token], isPrefixWellFormed: @escaping (ArraySlice<Token>) -> Bool) {
            self.tokens = tokens
            self.isPrefixWellFormed = isPrefixWellFormed
        }
    }

    private static let readLambdaArrowToken: ReadToken = { state, index in
        let scan = Unmanaged<LambdaArrowScanState>.fromOpaque(state).takeUnretainedValue()
        guard scan.tokens.indices.contains(index) else {
            return TokenCode.eof.rawValue
        }
        return tokenCode(scan.tokens[index].kind).rawValue
    }

    private static let validateLambdaArrowPrefix: LambdaArrowPrefixValid = { state, endIndex in
        let scan = Unmanaged<LambdaArrowScanState>.fromOpaque(state).takeUnretainedValue()
        guard endIndex >= 0, endIndex <= scan.tokens.count else {
            return 0
        }
        return scan.isPrefixWellFormed(scan.tokens[..<endIndex]) ? 1 : 0
    }

    static func lambdaArrowIndex(
        in tokens: [Token],
        diagnostics: DiagnosticEngine?,
        isWellFormedPrefix: @escaping (ArraySlice<Token>) -> Bool
    ) -> Int? {
        guard let selectLambdaArrow = lambdaArrowSelectionEntry else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        let scan = LambdaArrowScanState(tokens: tokens, isPrefixWellFormed: isWellFormedPrefix)
        let result = withExtendedLifetime(scan) {
            selectLambdaArrow(
                Unmanaged.passUnretained(scan).toOpaque(),
                readLambdaArrowToken,
                validateLambdaArrowPrefix,
                tokens.count
            )
        }
        guard result != UInt64.max else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        guard result > 0 else {
            return nil
        }
        guard let index = Int(exactly: result - 1), tokens.indices.contains(index) else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return index
    }
}

extension LeanParser {
    enum LambdaBodyProbe: UInt64 {
        case localFun = 1
        case localDecl = 2
        case valVarRecovery = 3
        case localAssign = 4
        case nominalDecl = 5
        case expression = 6
    }

    struct LambdaBodyProbeStep {
        let probe: LambdaBodyProbe
        let rollbackBeforeProbe: Bool
        let requiresDiagnosticsChanged: Bool
        let rejectOnFailure: Bool
        let isPlainExpressionParse: Bool
    }

    enum BlockTailKind: UInt8 {
        case missing = 0
        case other = 1
        case localDecl = 2
        case localFunDecl = 3
        case localNominalDecl = 4
        case localAssign = 5
        case memberAssign = 6
        case safeMemberAssign = 7
        case indexedAssign = 8
        case compoundAssign = 9
        case indexedCompoundAssign = 10
        case memberCompoundAssign = 11
        case callResultCompoundAssignment = 12
        case destructuringDecl = 13
    }

    private static let blockTrailingExpressionScalar = BlockTrailingExpressionScalar(resolve: resolveFeatureSymbol)

    static func blockHasTrailingExpression(
        lastKind: BlockTailKind,
        diagnostics: DiagnosticEngine?,
        fallbackRange: SourceRange?
    ) -> Bool? {
        guard let result = blockTrailingExpressionScalar?.call(BlockTrailingExpressionInput(kind: lastKind.rawValue)) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        return result.hasTrailingExpression == 1
    }

    enum LambdaBodyBlockAction: UInt8 {
        case rejectWithoutRollback = 1
        case rollbackAndReject = 2
        case adoptExpression = 3
        case adoptBlock = 4
    }

    static func lambdaBodyStatementProbePlan(
        startsValVar: Bool,
        diagnostics: DiagnosticEngine?,
        fallbackRange: SourceRange?
    ) -> [LambdaBodyProbeStep]? {
        guard let result = runScan(LambdaBodyPlanStatementInput(bytes: [startsValVar ? 1 : 0])) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        let words = result.output
        guard let rawCount = words.first, rawCount <= UInt64(Int.max) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        let count = Int(rawCount)
        guard count >= 0, words.count == 1 + count * 5 else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        var steps: [LambdaBodyProbeStep] = []
        steps.reserveCapacity(count)
        for index in 0..<count {
            let base = 1 + index * 5
            guard let probe = LambdaBodyProbe(rawValue: words[base]) else {
                reportUnavailable(diagnostics, at: fallbackRange)
                return nil
            }
            steps.append(LambdaBodyProbeStep(
                probe: probe,
                rollbackBeforeProbe: words[base + 1] != 0,
                requiresDiagnosticsChanged: words[base + 2] != 0,
                rejectOnFailure: words[base + 3] != 0,
                isPlainExpressionParse: words[base + 4] != 0
            ))
        }
        return steps
    }

    static func lambdaBodyBlockPlan(
        rangeCount: Int,
        statementCount: Int,
        lastKind: BlockTailKind,
        firstRangeAtZero: Bool,
        firstPlainExpression: Bool,
        diagnostics: DiagnosticEngine?,
        fallbackRange: SourceRange?
    ) -> (action: LambdaBodyBlockAction, hasTrailingExpression: Bool)? {
        guard let result = runWordBatch([LambdaBodyPlanBlockInput(
            rangeCount: UInt64(rangeCount),
            statementCount: UInt64(statementCount),
            lastKind: lastKind.rawValue,
            firstRangeAtZero: firstRangeAtZero ? 1 : 0,
            firstPlainExpression: firstPlainExpression ? 1 : 0
        )])?.first else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        guard let action = LambdaBodyBlockAction(rawValue: result.action) else {
            reportUnavailable(diagnostics, at: fallbackRange)
            return nil
        }
        return (action, result.hasTrailingExpression)
    }
}

extension LeanParser {
    /// Runs the Lean lambda body range scan through the generated typed binding.
    /// Input: `[count, tokenWords...]`; returns (start, endExclusive) pairs.
    static func lambdaBodyRangesScan(_ input: [UInt64]) -> [(Int, Int)]? {
        guard input.count >= 1, Int(input[0]) == input.count - 1 else { return nil }
        guard let result = runScan(LambdaBodyRangesInput(words: Array(input.dropFirst()))) else {
            return nil
        }
        let words = result.output
        guard let rawCount = words.first, rawCount <= UInt64(Int.max) else { return nil }
        let rangeCount = Int(rawCount)
        guard rangeCount >= 0, words.count == 1 + 2 * rangeCount else { return nil }
        var ranges: [(Int, Int)] = []
        ranges.reserveCapacity(rangeCount)
        for i in 0 ..< rangeCount {
            ranges.append((Int(words[1 + 2 * i]), Int(words[2 + 2 * i])))
        }
        return ranges
    }
}

extension LeanParser {
    struct LambdaDestructuringScan {
        var valid: Bool
        var entries: [(nameIndex: Int, hasValVar: Bool, mutable: Bool, propertyIndex: Int?)]
    }

    /// Token classes must match `LDCls` in ParserProofs/LambdaDestructuring.lean.
    static func lambdaDestructuringScan(
        tokenWords input: [UInt64], annotationEnds: [UInt64], typeBits: [UInt64]
    ) -> LambdaDestructuringScan? {
        let n = input.count
        let words = [UInt64(n)] + input + annotationEnds + typeBits
        guard let result = runScan(LambdaDestructuringInput(words: words)) else { return nil }
        let output = result.output
        guard output.count >= 2 else { return nil }
        let valid = output[0] != 0
        let entryCount = Int(output[1])
        guard output.count == 2 + entryCount * 4 else { return nil }
        var entries: [(Int, Bool, Bool, Int?)] = []
        for i in 0 ..< entryCount {
            let base = 2 + i * 4
            let property = output[base + 3]
            entries.append((
                nameIndex: Int(output[base]),
                hasValVar: output[base + 1] != 0,
                mutable: output[base + 2] != 0,
                propertyIndex: property == 0 ? nil : Int(property) - 1
            ))
        }
        return LambdaDestructuringScan(valid: valid, entries: entries)
    }
}

extension LeanParser {
    /// Returns the zero-based outer closing delimiter for a `()` or `[]`
    /// destructuring parameter, or nil when it is absent or unclosed.
    static func lambdaDestructuringCloseIndex(
        in tokens: [Token],
        diagnostics: DiagnosticEngine?
    ) -> Int? {
        var words = [UInt64(tokens.count)]
        words.reserveCapacity(tokens.count + 1)
        for token in tokens {
            words.append(UInt64(tokenCode(token.kind).rawValue))
        }
        guard let result = runScan(LambdaDestructuringCloseInput(words: words)),
              let output = result.output.first else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        guard output > 0 else { return nil }
        guard let index = Int(exactly: output - 1), tokens.indices.contains(index) else {
            reportUnavailable(diagnostics, at: tokens.first?.range)
            return nil
        }
        return index
    }
}

extension LeanParser {
    struct LambdaParamSegmentScan {
        var structuralValid: Bool
        var typeRanges: [(start: Int, end: Int)]
    }

    /// Token class encoding must match `LPSCls` in ParserProofs/LambdaParamSegment.lean.
    static func lambdaParamSegmentScan(
        tokenWords input: [UInt64], annotationEnds: [UInt64]
    ) -> LambdaParamSegmentScan? {
        let n = input.count
        let words = [UInt64(n)] + input + annotationEnds
        guard let result = runScan(LambdaParamSegmentInput(words: words)) else { return nil }
        let output = result.output
        guard output.count >= 2 else { return nil }
        let structuralValid = output[0] != 0
        let rangeCount = Int(output[1])
        guard output.count == 2 + rangeCount * 2 else { return nil }
        var ranges: [(Int, Int)] = []
        for index in 0 ..< rangeCount {
            ranges.append((Int(output[2 + index * 2]), Int(output[2 + index * 2 + 1])))
        }
        return LambdaParamSegmentScan(structuralValid: structuralValid, typeRanges: ranges)
    }
}

extension LeanParser {
    private typealias ScanLocalFunctionHeaderTail = @convention(c) (
        UnsafeMutableRawPointer, ReadToken, Int, Int, UInt8, UnsafeMutablePointer<Int>
    ) -> UInt64

    private static let localFunctionHeaderTailEntry = featureSymbol(
        "kswiftk_lean_parser_local_function_header_tail", as: ScanLocalFunctionHeaderTail.self
    )

    private static let readLocalFunctionHeaderToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        let kind = tokens[index].kind
        let code: TokenCode = kind == .softKeyword(.where) ? .whereKeyword : tokenCode(kind)
        return code.rawValue | (TypeRefParserCore.isTypeLikeNameToken(kind) ? 512 : 0)
    }

    static func localFunctionHeaderTail(
        in tokens: [Token], from start: Int, allowsWhereClause: Bool, diagnostics: DiagnosticEngine?
    ) -> (returnTypeEnd: Int, bodyStart: Int)? {
        guard start < tokens.endIndex else { return (start, start) }
        let kind = tokens[start].kind
        guard kind == .symbol(.colon) || (allowsWhereClause && kind == .softKeyword(.where)) else {
            return (start, start)
        }
        guard let scan = localFunctionHeaderTailEntry else {
            reportUnavailable(diagnostics, at: tokens[start].range)
            return nil
        }
        var returnTypeEnd = start
        let result = tokens.withUnsafeBufferPointer { buffer in
            withUnsafePointer(to: buffer) { state in
                scan(
                    UnsafeMutableRawPointer(mutating: state), readLocalFunctionHeaderToken,
                    buffer.count, start, allowsWhereClause ? 1 : 0, &returnTypeEnd
                )
            }
        }
        guard let bodyStart = Int(exactly: result),
              (start ... tokens.endIndex).contains(returnTypeEnd),
              (returnTypeEnd ... tokens.endIndex).contains(bodyStart)
        else {
            reportUnavailable(diagnostics, at: tokens[start].range)
            return nil
        }
        return (returnTypeEnd, bodyStart)
    }
}

extension LeanParser {
    static func topLevelFunctionReachability(_ input: [UInt64], outputCapacity: Int) -> [Int]? {
        guard !input.isEmpty, outputCapacity >= 0 else { return nil }
        guard let result = runScan(
            TopLevelFunctionReachabilityInput(words: input),
            capacityBoost: outputCapacity + 4
        ), result.valid != 0, result.omitted.count <= outputCapacity else { return nil }
        return result.omitted.map { Int($0) }
    }
}

extension LeanParser {
    static func trailingLambdaAcceptance(_ input: [UInt64]) -> Bool? {
        guard input.count >= 1 else { return nil }
        guard let result = runScan(TrailingLambdaAcceptanceInput(words: Array(input.dropFirst()))) else { return nil }
        guard result.accept <= 1 else { return nil }
        return result.accept == 1
    }
}
