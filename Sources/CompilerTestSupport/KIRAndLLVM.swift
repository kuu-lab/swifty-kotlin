#if canImport(Testing)
@testable import CompilerCore
import Testing

func findAllKIRFunctions(in module: KIRModule) -> [KIRFunction] {
    module.arena.declarations.compactMap { decl -> KIRFunction? in
        guard case let .function(function) = decl else { return nil }
        return function
    }
}

private struct MissingKIRFunctionError: Error {
    let name: String
}

func findKIRFunction(
    named name: String,
    in module: KIRModule,
    interner: StringInterner,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws -> KIRFunction {
    for declaration in module.arena.declarations {
        if let function = declaration.function, interner.resolve(function.name) == name {
            return function
        }
    }
    // 非テストターゲットでは TestingMacros が使えないため #require の代わりに
    // Issue.record + throw でテスト失敗とする。
    Issue.record(
        "KIR function '\(name)' not found in module",
        sourceLocation: sourceLocation
    )
    throw MissingKIRFunctionError(name: name)
}

func findKIRFunctionBody(
    named name: String,
    in module: KIRModule,
    interner: StringInterner,
    sourceLocation: Testing.SourceLocation = #_sourceLocation
) throws -> [KIRInstruction] {
    try findKIRFunction(
        named: name, in: module, interner: interner, sourceLocation: sourceLocation
    ).body
}

func extractCallees(
    from body: [KIRInstruction],
    interner: StringInterner
) -> [String] {
    body.compactMap { instruction -> String? in
        guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
        return interner.resolve(callee)
    }
}

func extractThrowFlags(
    from body: [KIRInstruction],
    interner: StringInterner
) -> [String: [Bool]] {
    body.reduce(into: [:]) { partial, instruction in
        guard case let .call(_, callee, _, _, canThrow, _, _, _) = instruction else { return }
        partial[interner.resolve(callee), default: []].append(canThrow)
    }
}

func extractVirtualCallees(
    from body: [KIRInstruction],
    interner: StringInterner
) -> [String] {
    body.compactMap { instruction -> String? in
        guard case let .virtualCall(_, callee, _, _, _, _, _, _) = instruction else { return nil }
        return interner.resolve(callee)
    }
}

func firstExprID(
    in ast: ASTModule,
    where predicate: (ExprID, Expr) -> Bool
) -> ExprID? {
    for index in ast.arena.exprs.indices {
        let exprID = ExprID(rawValue: Int32(index))
        guard let expr = ast.arena.expr(exprID) else { continue }
        if predicate(exprID, expr) {
            reportUncheckedMatches([exprID], in: ast)
            return exprID
        }
    }
    return nil
}

func nameRefCallExprID(
    named name: String,
    in ast: ASTModule,
    interner: StringInterner
) -> ExprID? {
    firstExprID(in: ast) { _, expr in
        guard case let .call(calleeExprID, _, _, _) = expr,
              let calleeExpr = ast.arena.expr(calleeExprID),
              case let .nameRef(calleeName, _) = calleeExpr
        else {
            return false
        }
        return interner.resolve(calleeName) == name
    }
}

extension KIRDecl {
    var function: KIRFunction? {
        guard case let .function(fn) = self else { return nil }
        return fn
    }
}

func makeModule(
    body: [KIRInstruction],
    interner: StringInterner,
    arena: KIRArena,
    fnName: String = "main",
    returnType: TypeID = TypeSystem().unitType
) -> (KIRModule, KIRDeclID) {
    let fn = KIRFunction(
        symbol: SymbolID(rawValue: 1),
        name: interner.intern(fnName),
        params: [],
        returnType: returnType,
        body: body,
        isSuspend: false,
        isInline: false
    )
    let declID = arena.appendDecl(.function(fn))
    let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declID])], arena: arena)
    return (module, declID)
}

func makeInlineBudgetTestFunction(symbol: Int32, bodyCount: Int = 0) -> KIRFunction {
    let interner = StringInterner()
    return KIRFunction(
        symbol: SymbolID(rawValue: symbol), name: interner.intern("f\(symbol)"), params: [],
        returnType: TypeSystem().unitType,
        body: Array(repeating: .nop, count: bodyCount), isSuspend: false, isInline: false
    )
}

func makeInlineFixtureFunction(
    _ name: String,
    symbol: Int32,
    interner: StringInterner,
    types: TypeSystem,
    body: [KIRInstruction] = [.returnUnit],
    isInline: Bool = false,
    isInlineOnly: Bool = false,
    params: [KIRParameter] = [],
    sourceRange: SourceRange? = nil
) -> KIRFunction {
    KIRFunction(
        symbol: SymbolID(rawValue: symbol), name: interner.intern(name),
        params: params, returnType: types.unitType,
        body: body, isSuspend: false, isInline: isInline,
        isInlineOnly: isInlineOnly, sourceRange: sourceRange
    )
}

func makeInlineFixtureModule(_ functions: [KIRFunction]) -> KIRModule {
    let arena = KIRArena()
    for function in functions {
        _ = arena.appendDecl(.function(function))
    }
    return KIRModule(files: [], arena: arena)
}

func makeInlineFixtureCall(
    to symbol: SymbolID?,
    callee: String,
    interner: StringInterner,
    arguments: [KIRExprID] = []
) -> KIRInstruction {
    .call(symbol: symbol, callee: interner.intern(callee), arguments: arguments, result: nil, canThrow: false)
}

func bodyInDecl(_ declID: KIRDeclID, module: KIRModule) -> [KIRInstruction] {
    module.arena.decl(declID)?.function?.body ?? []
}

func calleesInDecl(_ declID: KIRDeclID, module: KIRModule, interner: StringInterner) -> [String] {
    extractCallees(from: bodyInDecl(declID, module: module), interner: interner)
}
#endif
