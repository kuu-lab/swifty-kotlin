@testable import CompilerCore

#if canImport(Testing)
import Testing
#endif

// Path-scoped counterparts of the whole-arena search helpers in `ASTHelpers.swift`
// and `KIRAndLLVM.swift`. Bundled stdlib sources share one AST arena with the test
// input, and a consolidated test compiles several user sources into that same arena,
// so a search often has to be narrowed to a single source file. `isUserSourceExpr`
// only separates user code from bundled stdlib and cannot tell two user sources
// apart, which is why these take the source `path` explicitly.

func exprsInUncheckedBodies(_ exprs: [ExprID], in ast: ASTModule) -> [ExprID] {
    guard !ast.uncheckedBodyRanges.isEmpty else { return [] }
    return exprs.filter { exprID in
        guard let range = ast.arena.exprRange(exprID) else { return false }
        return ast.uncheckedBodyRanges[range.start.file]?.contains { $0.contains(range) } == true
    }
}

func reportUncheckedMatches(_ exprs: [ExprID], in ast: ASTModule) {
    let unchecked = exprsInUncheckedBodies(exprs, in: ast)
    guard !unchecked.isEmpty, unchecked.count == exprs.count else { return }
    #if canImport(Testing)
    Issue.record(
        "\(unchecked.count) matched expression(s) are inside bundled bodies that were not type-checked. Restrict the search to user sources or pass checkBundledBodies: true."
    )
    #endif
}

// The loaded SourceManager assigns one FileID per path. Resolve the path
// once rather than accessing and comparing its string for every expression.
// An empty path historically matches both a registered empty path and
// invalid FileIDs (SourceManager.path(of:) returns "" for those).
private func expressionFileMatcher(
    path: String, sourceManager: SourceManager
) -> ((FileID) -> Bool)? {
    if path.isEmpty {
        return { sourceManager.path(of: $0).isEmpty }
    }
    guard let file = sourceManager.fileID(forPath: path) else { return nil }
    return { $0 == file }
}

func firstExprID(
    in ast: ASTModule,
    path: String,
    ctx: CompilationContext,
    where predicate: (ExprID, Expr) -> Bool
) -> ExprID? {
    guard let matches = expressionFileMatcher(path: path, sourceManager: ctx.sourceManager) else {
        return nil
    }
    return firstExprID(in: ast) { exprID, expr in
        guard let range = ast.arena.exprRange(exprID), matches(range.start.file) else { return false }
        return predicate(exprID, expr)
    }
}

func allExprIDs(
    in ast: ASTModule,
    path: String,
    ctx: CompilationContext,
    where predicate: (ExprID, Expr) -> Bool
) -> [ExprID] {
    guard let matches = expressionFileMatcher(path: path, sourceManager: ctx.sourceManager) else {
        return []
    }
    var results: [ExprID] = []
    for index in ast.arena.exprs.indices {
        let exprID = ExprID(rawValue: Int32(index))
        guard let expr = ast.arena.expr(exprID),
              let range = ast.arena.exprRange(exprID),
              matches(range.start.file)
        else { continue }
        if predicate(exprID, expr) { results.append(exprID) }
    }
    reportUncheckedMatches(results, in: ast)
    return results
}

#if canImport(Testing)
func requireUniqueDirectCall(named name: String, path: String, in ctx: CompilationContext) throws -> ExprID {
    let ast = try #require(ctx.ast)
    let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
        guard case let .call(callee, _, _, _) = expr,
              case let .nameRef(calleeName, _) = ast.arena.expr(callee)
        else { return false }
        return ctx.interner.resolve(calleeName) == name
    }
    #expect(calls.count == 1)
    return try #require(calls.first)
}
#endif

func memberCallExprIDs(
    named name: String,
    in ast: ASTModule,
    path: String,
    ctx: CompilationContext,
    interner: StringInterner
) -> [ExprID] {
    let expectedCallee = interner.intern(name)
    let matches: [ExprID] = ast.arena.exprs.indices.compactMap { index in
        let exprID = ExprID(rawValue: Int32(index))
        guard let expr = ast.arena.expr(exprID),
              case let .memberCall(_, callee, _, _, range) = expr,
              callee == expectedCallee,
              ctx.sourceManager.path(of: range.start.file) == path
        else {
            return nil
        }
        return exprID
    }
    reportUncheckedMatches(matches, in: ast)
    return matches
}

func firstUserObjectLiteralDeclID(
    in ast: ASTModule,
    path: String,
    sourceManager: SourceManager
) -> DeclID? {
    for index in ast.arena.exprs.indices {
        let exprID = ExprID(rawValue: Int32(index))
        guard let expr = ast.arena.expr(exprID),
              case let .objectLiteral(_, declID, _) = expr,
              let declID,
              let range = ast.arena.exprRange(exprID),
              sourceManager.path(of: range.start.file) == path
        else { continue }
        return declID
    }
    return nil
}

func findMainBodyStatements(
    in ast: ASTModule,
    path: String,
    sourceManager: SourceManager,
    interner: StringInterner
) -> [ExprID]? {
    guard let fileID = sourceManager.fileID(forPath: path) else { return nil }
    let mainName = KnownCompilerNames(interner: interner).main
    for file in ast.files {
        guard file.fileID == fileID else { continue }
        for declID in file.topLevelDecls {
            guard let decl = ast.arena.decl(declID),
                  case let .funDecl(function) = decl,
                  function.name == mainName,
                  case let .block(statements, _) = function.body
            else { continue }
            return statements
        }
    }
    return nil
}
