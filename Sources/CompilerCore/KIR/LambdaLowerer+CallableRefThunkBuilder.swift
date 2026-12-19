struct CallableRefThunkBuilder {
    let symbol: SymbolID
    let name: InternedString
    let closureParam: KIRParameter?
    let captureParams: [KIRParameter]
    let valueParams: [KIRParameter]
    let returnType: TypeID
    let isSuspend: Bool
    private let arena: KIRArena
    private(set) var body: [KIRInstruction] = [.beginBlock]

    init(
        symbol: SymbolID,
        name: InternedString,
        closureParam: KIRParameter?,
        captureParams: [KIRParameter],
        valueParams: [KIRParameter],
        returnType: TypeID,
        isSuspend: Bool,
        arena: KIRArena
    ) {
        self.symbol = symbol
        self.name = name
        self.closureParam = closureParam
        self.captureParams = captureParams
        self.valueParams = valueParams
        self.returnType = returnType
        self.isSuspend = isSuspend
        self.arena = arena
    }

    var params: [KIRParameter] {
        (closureParam.map { [$0] } ?? captureParams) + valueParams
    }

    mutating func loadParameter(_ parameter: KIRParameter) -> KIRExprID {
        let reference = arena.appendExpr(.symbolRef(parameter.symbol), type: parameter.type)
        body.append(.constValue(result: reference, value: .symbolRef(parameter.symbol)))
        return reference
    }

    mutating func loadParameters(_ parameters: [KIRParameter]) -> [KIRExprID] {
        var references: [KIRExprID] = []
        for parameter in parameters {
            references.append(loadParameter(parameter))
        }
        return references
    }

    mutating func loadCaptures() -> [KIRExprID] {
        let slots = captureParams.map { closureParam ?? $0 }
        return loadParameters(slots)
    }

    mutating func loadValueParameters(
        normalize: (KIRExprID, KIRParameter, inout [KIRInstruction]) -> KIRExprID
    ) -> [KIRExprID] {
        let parameters = valueParams
        var references: [KIRExprID] = []
        for parameter in parameters {
            let reference = loadParameter(parameter)
            references.append(normalize(reference, parameter, &body))
        }
        return references
    }

    mutating func emit<Result>(_ emitter: (inout [KIRInstruction]) -> Result) -> Result {
        emitter(&body)
    }

    mutating func returnValue(_ value: KIRExprID) {
        body.append(.returnValue(value))
    }

    mutating func returnResult(_ result: KIRExprID, types: TypeSystem) {
        switch types.kind(of: returnType) {
        case .unit, .nothing(.nonNull):
            body.append(.returnUnit)
        default:
            body.append(.returnValue(result))
        }
    }

    mutating func finish(in ctx: KIRLoweringContext) {
        body.append(.endBlock)
        let declID = arena.appendDecl(.function(KIRFunction(
            symbol: symbol,
            name: name,
            params: params,
            returnType: returnType,
            body: body,
            isSuspend: isSuspend,
            isInline: false
        )))
        ctx.appendGeneratedCallableDecl(declID)
    }
}

extension LambdaLowerer {
    func makeCallableRefThunkBuilder(
        _ exprID: ExprID,
        symbol: SymbolID,
        name: InternedString,
        hasClosureParam: Bool,
        captureArguments: [KIRExprID],
        valueParamTypes: [TypeID],
        returnType: TypeID,
        isSuspend: Bool,
        sema: SemaModule,
        arena: KIRArena
    ) -> CallableRefThunkBuilder {
        CallableRefThunkBuilder(
            symbol: symbol,
            name: name,
            closureParam: hasClosureParam
                ? KIRParameter(symbol: syntheticLambdaClosureParamSymbol(lambdaExprID: exprID), type: sema.types.intType)
                : nil,
            captureParams: captureArguments.enumerated().map { index, capture in
                KIRParameter(
                    symbol: syntheticLambdaCaptureParamSymbol(lambdaExprID: exprID, captureIndex: index),
                    type: arena.exprType(capture) ?? sema.types.anyType
                )
            },
            valueParams: valueParamTypes.enumerated().map { index, type in
                KIRParameter(symbol: syntheticLambdaParamSymbol(lambdaExprID: exprID, paramIndex: index), type: type)
            },
            returnType: returnType,
            isSuspend: isSuspend,
            arena: arena
        )
    }
}
