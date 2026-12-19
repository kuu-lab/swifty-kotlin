import Foundation

// MARK: - FunctionLambdaSupport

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
        UInt64(parameter.transportOrdinal)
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

    private static let readFunctionTypeHeaderToken: ReadToken = { state, index in
        let tokens = state.assumingMemoryBound(to: UnsafeBufferPointer<Token>.self).pointee
        guard tokens.indices.contains(index) else { return TokenCode.eof.rawValue }
        return switch tokens[index].kind {
        case .keyword(.suspend): TokenCode.suspendModifier.rawValue
        case let .softKeyword(keyword) where keyword.rawValue == "suspend": TokenCode.suspendModifier.rawValue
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
        let tokenCount = input.count - 1
        guard let result = runScan(
            LambdaBodyRangesInput(words: Array(input.dropFirst())),
            capacityBoost: tokenCount
        ) else {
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

// MARK: - BuilderReceiverConstraints

extension LeanParser {
    private static let builderReceiverSessionBinding = BuilderReceiverSessionScalar(resolve: resolveFeatureSymbol)

    static func builderReceiverSessionIsOpen(finalized: Bool, classTypeParameterCount: Int? = nil) -> Bool {
        let input = BuilderReceiverSessionInput(
            finalized: finalized,
            memberExtension: classTypeParameterCount != nil,
            classParameters: UInt64(clamping: classTypeParameterCount ?? 0)
        )
        return requireLeanResult(builderReceiverSessionBinding?.call(input)).isOpen
    }

    static func builderReceiverReferencesSession(
        _ receiver: TypeID,
        variables: [SymbolID: TypeVarID],
        types: TypeSystem
    ) -> Bool {
        var symbols = variables.keys.map { builderReceiverWord($0.rawValue) }
        symbols += builderReceiverParameters(in: receiver, includingThrows: false, types: types)
        let input = BuilderReceiverVariableReferencesInput(
            symbols: symbols,
            sessionSymbolCount: UInt64(variables.count)
        )
        return requireLeanResult(runScan(input)).referenced
    }

    static func selectBuilderReceiverConstraints(
        _ constraints: [VariableConstraint],
        variables: [SymbolID: TypeVarID],
        types: TypeSystem
    ) -> [VariableConstraint]? {
        var words = variables.keys.map { builderReceiverWord($0.rawValue) }
        words += variables.values.map { builderReceiverWord($0.rawValue) }
        // Each row stores both lengths, followed by direct variable IDs and parameter tokens.
        for constraint in constraints {
            var directVariables: [UInt64] = []
            var parameters: [UInt64] = []
            for operand in [constraint.left, constraint.right] {
                switch operand {
                case let .variable(variable):
                    directVariables.append(builderReceiverWord(variable.rawValue))
                case let .type(type):
                    parameters += builderReceiverParameters(in: type, includingThrows: true, types: types)
                }
            }
            words.append(UInt64(directVariables.count))
            words.append(UInt64(parameters.count))
            words += directVariables
            words += parameters
        }

        let input = BuilderReceiverConstraintSelectionInput(
            words: words,
            sessionSymbolCount: UInt64(variables.count),
            sessionVariableCount: UInt64(variables.count),
            constraintCount: UInt64(constraints.count)
        )
        let result = requireLeanResult(runScan(input))
        precondition(result.valid)
        guard !result.indices.isEmpty else { return nil }
        return result.indices.map { constraints[Int($0)] }
    }

    private static func builderReceiverWord(_ rawValue: Int32) -> UInt64 {
        UInt64(UInt32(bitPattern: rawValue))
    }

    private static func builderReceiverParameters(
        in root: TypeID,
        includingThrows: Bool,
        types: TypeSystem
    ) -> [UInt64] {
        var parameters: [UInt64] = []
        var pending = [root]
        var visited: Set<TypeID> = []
        while let type = pending.popLast() {
            guard visited.insert(type).inserted else { continue }
            switch types.kind(of: type) {
            case let .typeParam(parameter):
                let symbol = builderReceiverWord(parameter.symbol.rawValue)
                // Bit 32 carries capture state independently of the signed symbol ID.
                parameters.append(symbol | (parameter.capture == nil ? 0 : 1 << 32))
            case let .classType(classType):
                for argument in types.allTypeArguments(for: classType) {
                    switch argument {
                    case let .invariant(inner), let .out(inner), let .in(inner):
                        pending.append(inner)
                    case .star:
                        break
                    }
                }
            case let .functionType(function):
                pending += function.contextReceivers
                if let receiver = function.receiver {
                    pending.append(receiver)
                }
                pending += function.params
                pending.append(function.returnType)
                if includingThrows {
                    pending += function.throws
                }
            case let .intersection(parts):
                pending += parts
            case let .kClassType(kClassType):
                pending.append(kClassType.argument)
            default:
                break
            }
        }
        return parameters
    }
}

// MARK: - CallableReferenceBranchAdaptation

enum CallableReferenceBranchPathNode {
    case block(ExprID)
    case blockWithoutTrailingExpression(ExprID)
    case functionReference(ExprID)
    case propertyReference(ExprID)
    case other(ExprID)
}

struct CallableReferenceBranchFacts {
    let sameTypeAsResult: Bool
    let isFunctionType: Bool
    let isSubtypeOfResult: Bool
    let path: [CallableReferenceBranchPathNode]
}

struct CallableReferenceBranchAdaptationPlan {
    let branchIndex: Int
    let reference: ExprID
    let wrappers: [ExprID]
}

extension LeanParser {
    static func callableReferenceBranchAdaptationPlans(
        resultIsFunctionType: Bool,
        expressionCount: Int,
        branchTypeCount: Int,
        branches: [CallableReferenceBranchFacts]
    ) -> [CallableReferenceBranchAdaptationPlan] {
        var bytes: [UInt8] = []
        appendBranchWord(&bytes, resultIsFunctionType ? 1 : 0)
        appendBranchWord(&bytes, UInt64(max(0, expressionCount)))
        appendBranchWord(&bytes, UInt64(max(0, branchTypeCount)))
        appendBranchWord(&bytes, UInt64(branches.count))
        for branch in branches {
            appendBranchWord(&bytes, branch.sameTypeAsResult ? 1 : 0)
            appendBranchWord(&bytes, branch.isFunctionType ? 1 : 0)
            appendBranchWord(&bytes, branch.isSubtypeOfResult ? 1 : 0)
            appendBranchWord(&bytes, UInt64(branch.path.count))
            for node in branch.path {
                let tag: UInt64
                let expression: ExprID
                switch node {
                case let .block(id):
                    tag = 0
                    expression = id
                case let .blockWithoutTrailingExpression(id):
                    tag = 1
                    expression = id
                case let .functionReference(id):
                    tag = 2
                    expression = id
                case let .propertyReference(id):
                    tag = 3
                    expression = id
                case let .other(id):
                    tag = 4
                    expression = id
                }
                appendBranchWord(&bytes, tag)
                appendBranchWord(&bytes, UInt64(UInt32(bitPattern: expression.rawValue)))
            }
        }
        let result = requireLeanResult(runScan(
            CallableReferenceBranchAdaptationInput(bytes: bytes),
            capacityBoost: branches.reduce(0) { $0 + $1.path.count + 3 }
        ))
        let words = result.words
        guard words.count >= 2, words[0] == 1,
              let planCount = Int(exactly: words[1])
        else {
            preconditionFailure("The bundled Lean library returned an invalid callable reference branch plan.")
        }
        var offset = 2
        var plans: [CallableReferenceBranchAdaptationPlan] = []
        plans.reserveCapacity(planCount)
        for _ in 0 ..< planCount {
            guard offset + 3 <= words.count,
                  let branchIndex = Int(exactly: words[offset]),
                  let reference = expressionID(words[offset + 1]),
                  let wrapperCount = Int(exactly: words[offset + 2]),
                  wrapperCount <= words.count - offset - 3
            else {
                preconditionFailure("The bundled Lean library returned a malformed callable reference branch plan.")
            }
            let wrappers = words[(offset + 3) ..< (offset + 3 + wrapperCount)].compactMap(expressionID)
            guard wrappers.count == wrapperCount else {
                preconditionFailure("The bundled Lean library returned an invalid callable reference wrapper ID.")
            }
            plans.append(CallableReferenceBranchAdaptationPlan(
                branchIndex: branchIndex,
                reference: reference,
                wrappers: wrappers
            ))
            offset += 3 + wrapperCount
        }
        guard offset == words.count else {
            preconditionFailure("The bundled Lean library returned trailing callable reference branch plan data.")
        }
        return plans
    }

    private static func appendBranchWord(_ bytes: inout [UInt8], _ word: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64(shift)))
        }
    }

    private static func expressionID(_ word: UInt64) -> ExprID? {
        guard let raw = UInt32(exactly: word) else { return nil }
        return ExprID(rawValue: Int32(bitPattern: raw))
    }
}

// MARK: - ClosureLambdaCapturePrefix

struct LambdaClosureCapturePrefixQuery {
    let lambdaExprID: Int64
    let parameterSymbols: [Int32]
    let callSiteArities: [Int]
}

extension LeanParser {
    /// Plans closure conversion from the lambda's ordered parameter symbols
    /// and all call-site arities found by symbol or synthetic name.
    static func closureLambdaCapturePrefixCounts(
        _ queries: [LambdaClosureCapturePrefixQuery]
    ) -> [Int]? {
        guard !queries.isEmpty else { return [] }
        guard queries.allSatisfy({ $0.callSiteArities.allSatisfy { $0 >= 0 } }) else { return nil }

        var words: [UInt64] = [UInt64(queries.count)]
        for query in queries {
            words.append(UInt64(bitPattern: query.lambdaExprID))
            words.append(UInt64(query.parameterSymbols.count))
            words.append(contentsOf: query.parameterSymbols.map { UInt64(bitPattern: Int64($0)) })
            words.append(UInt64(query.callSiteArities.count))
            words.append(contentsOf: query.callSiteArities.map { UInt64($0) })
        }

        guard let result = runScan(ClosureLambdaCapturePrefixInput(words: words)),
              result.captureCounts.count == queries.count
        else {
            return nil
        }

        var captureCounts: [Int] = []
        captureCounts.reserveCapacity(queries.count)
        for (rawCount, query) in zip(result.captureCounts, queries) {
            guard let captureCount = Int(exactly: rawCount), captureCount <= query.parameterSymbols.count else {
                return nil
            }
            captureCounts.append(captureCount)
        }
        return captureCounts
    }
}

// MARK: - ErasedGenericReturnLambdaClaims

extension LeanParser {
    static func erasedGenericReturnLambdaClaims(words: [UInt64]) -> [UInt64]? {
        guard let result = runScan(
            ErasedGenericReturnLambdaClaimsInput(words: words),
            capacityBoost: words.count
        ), result.words.count.isMultiple(of: 3) else {
            return nil
        }
        return result.words
    }
}

// MARK: - LambdaReturnTypeOverload

extension LeanParser {
    enum LambdaReturnTypeStartAction: UInt8 {
        case resolveContextually = 0
        case ambiguous = 1
        case probe = 2
    }

    enum LambdaReturnTypeProbeAction: UInt8 {
        case resolveOriginal = 0
        case resolveViableContextually = 1
        case ambiguous = 2
        case refine = 3
    }

    enum LambdaReturnTypeRefinementAction {
        case resolveOriginal
        case resolveCandidate(Int)
        case ambiguous([Int])
    }

    enum MappedLambdaReturn: UInt8 {
        case missingFunctionParameter = 0
        case incompatible = 1
        case compatible = 2
    }

    private static let lambdaReturnTypeStartBinding = LambdaReturnTypeStartScalar(resolve: resolveFeatureSymbol)
    private static let lambdaReturnTypeProbeBinding = LambdaReturnTypeProbeScalar(resolve: resolveFeatureSymbol)

    static func lambdaReturnTypeStart(
        blocked: Bool,
        annotated: Bool,
        unresolvedImplicitParameter: Bool,
        inputOnly: Bool,
        functionParameterCount: Int,
        functionArgumentCount: Int
    ) -> LambdaReturnTypeStartAction {
        let result = requireLeanResult(lambdaReturnTypeStartBinding?.call(LambdaReturnTypeStartInput(
            blocked: blocked ? 1 : 0,
            annotated: annotated ? 1 : 0,
            unresolvedImplicitParameter: unresolvedImplicitParameter ? 1 : 0,
            inputOnly: inputOnly ? 1 : 0,
            functionParameterCount: UInt64(functionParameterCount),
            functionArgumentCount: UInt64(functionArgumentCount)
        )))
        return requireLeanResult(LambdaReturnTypeStartAction(rawValue: result.action))
    }

    static func lambdaReturnTypeAfterProbe(
        viableCount: Int,
        literalCount: Int,
        literalIsInputOnly: Bool,
        allExternal: Bool,
        annotated: Bool
    ) -> LambdaReturnTypeProbeAction {
        let result = requireLeanResult(lambdaReturnTypeProbeBinding?.call(LambdaReturnTypeProbeInput(
            viableCount: UInt64(viableCount),
            literalCount: UInt64(literalCount),
            literalIsInputOnly: literalIsInputOnly ? 1 : 0,
            allExternal: allExternal ? 1 : 0,
            annotated: annotated ? 1 : 0
        )))
        return requireLeanResult(LambdaReturnTypeProbeAction(rawValue: result.action))
    }

    static func lambdaReturnTypeRefinement(
        hasFunctionArgument: Bool,
        mappedReturns: [MappedLambdaReturn]
    ) -> LambdaReturnTypeRefinementAction {
        let result = requireLeanResult(runScan(LambdaReturnTypeRefinementInput(
            mappedReturns: mappedReturns.map(\.rawValue),
            hasFunctionArgument: hasFunctionArgument
        ), capacityBoost: mappedReturns.count + 1))
        let indices = result.words.dropFirst().map { index in
            precondition(index < UInt64(mappedReturns.count), "Invalid Lean lambda return candidate index")
            return Int(index)
        }

        switch result.words.first {
        case 0 where indices.isEmpty:
            return .resolveOriginal
        case 1 where indices.count == 1:
            return .resolveCandidate(indices[0])
        case 2 where indices.count > 1:
            return .ambiguous(indices)
        default:
            preconditionFailure("Invalid Lean lambda return refinement plan")
        }
    }
}

// MARK: - FunctionValueSAMWrapper

extension LeanParser {
    enum FunctionValueSAMWrapperPlan: UInt8 {
        case noWrapper = 0
        case direct = 1
        case nullPreserving = 2
    }

    private static let functionValueSAMWrapperScalarBinding = FunctionValueSAMWrapperScalar(
        resolve: resolveFeatureSymbol
    )

    static func functionValueSAMWrapperPlan(
        source: Nullability,
        target: Nullability,
        hasInvoke: Bool
    ) -> FunctionValueSAMWrapperPlan? {
        guard let result = functionValueSAMWrapperScalarBinding?.call(FunctionValueSAMWrapperInput(
            sourceCanBeNull: source == .nonNull ? 0 : 1,
            targetCanBeNull: target == .nonNull ? 0 : 1,
            hasInvoke: hasInvoke ? 1 : 0
        )) else { return nil }
        return FunctionValueSAMWrapperPlan(rawValue: result.planCode)
    }
}

// MARK: - SamFactoryRefinement

extension LeanParser {
    static func samFactoryAcceptsLambdaArity(lambdaParams: Int, functionParams: Int) -> Bool {
        let input = SamFactoryLambdaArityInput(
            lambdaParams: UInt64(lambdaParams),
            functionParams: UInt64(functionParams)
        )
        guard let result = runWordBatch([input])?.first else {
            fatalError("Lean SAM factory lambda arity check failed")
        }
        return result.accepts
    }

    static func samFactoryAllowsReturnTypeRefinement(
        _ candidates: [(shape: FunctionType?, annotated: Bool)]
    ) -> Bool {
        func encodeType(_ type: TypeID) -> UInt64 {
            UInt64(UInt32(bitPattern: type.rawValue))
        }

        // Each frame starts with its width. A zero width marks a missing
        // shape, and a zero receiver word represents an absent receiver.
        var words: [UInt64] = []
        for (shape, annotated) in candidates {
            guard let shape else {
                words.append(0)
                continue
            }
            words.append(UInt64(4 + shape.params.count + shape.contextReceivers.count))
            words.append(annotated ? 1 : 0)
            words.append(shape.isSuspend ? 1 : 0)
            words.append(shape.receiver.map { encodeType($0) + 1 } ?? 0)
            words.append(UInt64(shape.params.count))
            words.append(contentsOf: shape.params.map(encodeType))
            words.append(contentsOf: shape.contextReceivers.map(encodeType))
        }
        guard let result = runScan(SamFactoryRefinementInput(candidateWords: words)) else {
            fatalError("Lean SAM factory return type refinement failed")
        }
        return result.allowsRefinement
    }
}

// MARK: - SnapshotLambdaSymbol

extension LeanParser {
    private static func lambdaSymbolEncoding(owner: ExprID, slot: Int) -> SnapshotLambdaSymbolEncodeResult? {
        let input = SnapshotLambdaSymbolEncodeInput(
            ownerBits: UInt32(bitPattern: owner.rawValue),
            slotBits: UInt64(bitPattern: Int64(slot))
        )
        return runWordBatch([input])?.first
    }

    static func encodeSnapshotLambdaSymbol(owner: ExprID, slot: Int) -> SymbolID? {
        guard let result = lambdaSymbolEncoding(owner: owner, slot: slot), result.valid else { return nil }
        return SymbolID(rawValue: Int32(bitPattern: result.symbolBits))
    }

    static func liveLambdaParameterSymbol(owner: ExprID, slot: Int) -> SymbolID {
        guard let result = lambdaSymbolEncoding(owner: owner, slot: slot) else {
            preconditionFailure("Lean lambda parameter symbol encoding is unavailable")
        }
        return SymbolID(rawValue: Int32(bitPattern: result.symbolBits))
    }

    static func decodeSnapshotLambdaSymbol(_ symbol: SymbolID) -> (owner: ExprID, slot: Int)? {
        let input = SnapshotLambdaSymbolDecodeInput(symbolBits: UInt32(bitPattern: symbol.rawValue))
        guard let result = runWordBatch([input])?.first, result.valid else { return nil }
        return (ExprID(rawValue: Int32(bitPattern: result.owner)), Int(result.slot))
    }
}
