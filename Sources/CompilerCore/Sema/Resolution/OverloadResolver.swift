public struct CallArg {
    public let label: InternedString?
    public let isSpread: Bool
    public let type: TypeID
    public let signedIntegerLiteral: Int64?
    public let unsignedIntegerLiteral: UInt64?
    public let isTrailingLambda: Bool?
    public let isLambdaLiteral: Bool
    public let lambdaInputAnnotations: [Bool]?
    public let isCallableReference: Bool
    public let bindsToLastParameter: Bool

    public init(
        label: InternedString? = nil,
        isSpread: Bool = false,
        type: TypeID,
        signedIntegerLiteral: Int64? = nil,
        unsignedIntegerLiteral: UInt64? = nil,
        isTrailingLambda: Bool? = nil,
        isLambdaLiteral: Bool = false,
        lambdaInputAnnotations: [Bool]? = nil,
        isCallableReference: Bool = false,
        bindsToLastParameter: Bool = false
    ) {
        self.label = label
        self.isSpread = isSpread
        self.type = type
        self.signedIntegerLiteral = signedIntegerLiteral
        self.unsignedIntegerLiteral = unsignedIntegerLiteral
        self.isTrailingLambda = isTrailingLambda
        self.isLambdaLiteral = isLambdaLiteral
        self.lambdaInputAnnotations = lambdaInputAnnotations
        self.isCallableReference = isCallableReference
        self.bindsToLastParameter = bindsToLastParameter
    }

    package static func source(
        _ argument: CallArgument, type: TypeID, callRange: SourceRange, ast: ASTModule,
        signedIntegerLiteral: Int64? = nil, unsignedIntegerLiteral: UInt64? = nil
    ) -> CallArg {
        let flags: (trailing: Bool, lambda: Bool, reference: Bool)
        switch ast.arena.expr(argument.expr) {
        case let .lambdaLiteral(_, _, _, range):
            flags = (range.end == callRange.end, true, false)
        case .callableRef:
            flags = (false, false, true)
        case nil:
            // Existing rows never change, but an invalid positive ID could
            // become valid on a concurrent append. Preserve the old secondary
            // reads on this malformed path.
            let isLambda = if case .lambdaLiteral = ast.arena.expr(argument.expr) { true } else { false }
            let isReference = if case .callableRef = ast.arena.expr(argument.expr) { true } else { false }
            flags = (false, isLambda, isReference)
        default:
            flags = (false, false, false)
        }
        return CallArg(
            label: argument.label, isSpread: argument.isSpread, type: type,
            signedIntegerLiteral: signedIntegerLiteral, unsignedIntegerLiteral: unsignedIntegerLiteral,
            isTrailingLambda: flags.trailing, isLambdaLiteral: flags.lambda,
            lambdaInputAnnotations: lambdaInputAnnotations(of: argument.expr, ast: ast),
            isCallableReference: flags.reference
        )
    }

    private static func lambdaInputAnnotations(of expr: ExprID, ast: ASTModule) -> [Bool]? {
        switch ast.arena.expr(expr) {
        case .lambdaLiteral:
            return ast.arena.lambdaParamTypeRefs(for: expr)?.map { $0 != nil } ?? []
        case let .blockExpr(statements, _, _) where ast.arena.isAnonymousFunction(expr):
            guard let declaration = statements.first,
                  case let .localFunDecl(_, receiverType, valueParams, _, _, _, _, _, _) = ast.arena.expr(declaration)
            else {
                return nil
            }
            return (receiverType == nil ? [] : [true]) + valueParams.map { $0.type != nil }
        default:
            return nil
        }
    }
}

func hasImplicitIntegerCoercionAnnotation(
    _ annotations: [MetadataAnnotationRecord],
    forParameter: Bool
) -> Bool {
    annotations.contains { annotation in
        guard annotation.annotationFQName == KnownCompilerAnnotation.implicitIntegerCoercion.qualifiedName else {
            return false
        }
        switch annotation.useSiteTarget?.lowercased() {
        case nil:
            return true
        case "param" where forParameter:
            return true
        case "property" where !forParameter:
            return true
        default:
            return false
        }
    }
}

func implicitSignedIntegerCoercion(
    _ value: Int64,
    parameterType: TypeID,
    types: TypeSystem
) -> (type: TypeID, constant: KIRExprKind)? {
    let targetType = types.makeNonNullable(parameterType)
    guard case let .primitive(primitive, _) = types.kind(of: targetType) else {
        return nil
    }
    guard let constant = LeanParser.implicitIntegerCoercionConstant(value, target: primitive) else {
        return nil
    }
    return (targetType, constant)
}

public struct TypeAliasConstructorContext {
    public let typeParameterSymbols: [SymbolID]
    public let expandedType: TypeID
    public let resultType: TypeID?
    public let typeAliasSymbol: SymbolID?
    public let innerOuterReceiverType: TypeID?
    public let outerTypeParameterSymbols: [SymbolID]

    public init(
        typeParameterSymbols: [SymbolID],
        expandedType: TypeID,
        resultType: TypeID? = nil,
        typeAliasSymbol: SymbolID? = nil,
        innerOuterReceiverType: TypeID? = nil,
        outerTypeParameterSymbols: [SymbolID] = []
    ) {
        self.typeParameterSymbols = typeParameterSymbols
        self.expandedType = expandedType
        self.resultType = resultType
        self.typeAliasSymbol = typeAliasSymbol
        self.innerOuterReceiverType = innerOuterReceiverType
        self.outerTypeParameterSymbols = outerTypeParameterSymbols
    }
}

public struct CallExpr {
    public let range: SourceRange
    public let calleeName: InternedString
    public let args: [CallArg]
    public let explicitTypeArgs: [TypeID]
    public let dispatchReceiverTypes: [TypeID]
    public let boundObjectDispatchReceiverCandidates: Set<SymbolID>
    public let typeAliasConstructor: TypeAliasConstructorContext?
    public let elvisLhsExpectedTypeHint: Bool
    public let elvisRhsCallResultTypeHint: TypeID?
    public let isOperatorCall: Bool
    /// Nominal anchor for an intrinsic primitive dispatch receiver when the
    /// call uses ordinary declared infix members, rather than dotted numeric
    /// compatibility overloads.
    public let primitiveDispatchReceiverAnchor: SymbolID?

    public init(range: SourceRange, calleeName: InternedString, args: [CallArg], explicitTypeArgs: [TypeID] = [], dispatchReceiverTypes: [TypeID] = [], boundObjectDispatchReceiverCandidates: Set<SymbolID> = [], typeAliasConstructor: TypeAliasConstructorContext? = nil, elvisLhsExpectedTypeHint: Bool = false, elvisRhsCallResultTypeHint: TypeID? = nil, isOperatorCall: Bool = false, primitiveDispatchReceiverAnchor: SymbolID? = nil) {
        self.range = range
        self.calleeName = calleeName
        self.args = args
        self.explicitTypeArgs = explicitTypeArgs
        self.dispatchReceiverTypes = dispatchReceiverTypes
        self.boundObjectDispatchReceiverCandidates = boundObjectDispatchReceiverCandidates
        self.typeAliasConstructor = typeAliasConstructor
        self.elvisLhsExpectedTypeHint = elvisLhsExpectedTypeHint
        self.elvisRhsCallResultTypeHint = elvisRhsCallResultTypeHint
        self.isOperatorCall = isOperatorCall
        self.primitiveDispatchReceiverAnchor = primitiveDispatchReceiverAnchor
    }
}

public struct ResolvedCall {
    public let chosenCallee: SymbolID?
    public let substitutedTypeArguments: [TypeVarID: TypeID]
    public let parameterMapping: [Int: Int]
    public let contextParameterArgumentMapping: [Int: Int]
    public let diagnostic: Diagnostic?
    public let defaultArgumentOwner: SymbolID?

    public init(
        chosenCallee: SymbolID?,
        substitutedTypeArguments: [TypeVarID: TypeID],
        parameterMapping: [Int: Int],
        contextParameterArgumentMapping: [Int: Int] = [:],
        diagnostic: Diagnostic?,
        defaultArgumentOwner: SymbolID? = nil
    ) {
        self.chosenCallee = chosenCallee
        self.substitutedTypeArguments = substitutedTypeArguments
        self.parameterMapping = parameterMapping
        self.contextParameterArgumentMapping = contextParameterArgumentMapping
        self.diagnostic = diagnostic
        self.defaultArgumentOwner = defaultArgumentOwner
    }
}

public struct ProbedCallCandidate {
    public let symbol: SymbolID

    public init(symbol: SymbolID) {
        self.symbol = symbol
    }
}

public struct ProbedCallResult {
    public let viableCandidates: [ProbedCallCandidate]
    public let failureDiagnostics: [Diagnostic]
    public let mostSpecificCandidate: SymbolID?

    public init(
        viableCandidates: [ProbedCallCandidate],
        failureDiagnostics: [Diagnostic] = [],
        mostSpecificCandidate: SymbolID? = nil
    ) {
        self.viableCandidates = viableCandidates
        self.failureDiagnostics = failureDiagnostics
        self.mostSpecificCandidate = mostSpecificCandidate
    }
}

final class OverloadResolver {
    var cacheContext: SemaCacheContext?

    init() {}
}
