#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct WhereClauseLeanTests {
    @Test
    func nestedGenericConstraintsPreserveASTAndDiagnostics() throws {
        let source = """
        interface Marker
        class Box<T> where T : Comparable<Pair<T, String>>, T : Marker
        fun <T> identity(value: T): T where T : Comparable<Pair<T, String>>, T : Marker = value
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let file = try #require(ast.files.first)
        let declarations = file.topLevelDecls.compactMap { ast.arena.decl($0) }
        let box = try #require(declarations.compactMap { declaration -> ClassDecl? in
            guard case let .classDecl(value) = declaration, context.interner.resolve(value.name) == "Box" else {
                return nil
            }
            return value
        }.first)
        let identity = try #require(declarations.compactMap { declaration -> FunDecl? in
            guard case let .funDecl(value) = declaration, context.interner.resolve(value.name) == "identity" else {
                return nil
            }
            return value
        }.first)

        #expect(context.diagnostics.diagnostics.map(\.code).isEmpty)
        #expect(box.typeParams.first?.upperBounds.count == 2)
        #expect(identity.typeParams.first?.upperBounds.count == 2)
        try expectNestedPairBound(box.typeParams[0].upperBounds[0], in: ast, interner: context.interner)
        try expectNestedPairBound(identity.typeParams[0].upperBounds[0], in: ast, interner: context.interner)
    }

    @Test
    func whereBoundsFollowInlineBoundsAndRetainDuplicates() throws {
        let source = """
        class Box<T : Inline, U, V> where U : First, T : Second, Unknown : Ignored, `T` : Second, U : Last
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let file = try #require(ast.files.first)
        let declaration = try #require(file.topLevelDecls.first.flatMap(ast.arena.decl))
        guard case let .classDecl(box) = declaration else {
            Issue.record("Expected Box class declaration")
            return
        }

        let bounds = box.typeParams.map { parameter in
            parameter.upperBounds.compactMap { bound -> String? in
                guard case let .named(path, _, _) = ast.arena.typeRef(bound) else { return nil }
                return path.first.map(context.interner.resolve)
            }
        }
        #expect(box.typeParams.map { context.interner.resolve($0.name) } == ["T", "U", "V"])
        #expect(bounds == [["Inline", "Second", "Second"], ["First", "Last"], []])
        #expect(box.typeParams.map { $0.upperBounds.count } == [3, 2, 0])
        #expect(context.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func duplicateParameterNamesShareTheSameClauseChain() throws {
        let parameterNames: [UInt64] = [10, 20, 10, 30]
        let clauseNames: [UInt64] = [20, 10, 40, 10, 20, 10]
        let result = try #require(LeanParser.runScan(
            WhereClauseBoundsInput(names: parameterNames + clauseNames, parameterCount: UInt64(parameterNames.count))
        ))

        #expect(result.links == [2, 1, 2, 0, 5, 4, 0, 6, 0, 0])
    }

    @Test
    func missingWhereBoundKeepsPreviousDiagnosticRange() throws {
        let source = "fun <T> identity(value: T) where T : , T : Marker = value"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = context.diagnostics.diagnostics
        let diagnostic = try #require(diagnostics.first)
        let colon = try #require(lex(source).tokens.first { $0.kind == .symbol(.colon) && $0.range.start.offset > 30 })

        #expect(diagnostics.map(\.code) == ["KSWIFTK-PARSE-0020"])
        #expect(diagnostic.primaryRange == colon.range)
        #expect(ast.files.first != nil)
    }

    @Test
    func assignmentBodyIsNotScannedAsAnotherConstraint() throws {
        let (ast, context) = try buildASTModule(
            from: "fun <T> identity(value: T) where T : Any = T : Marker",
            includeStdlib: false
        )
        let declarations = try #require(ast.files.first).topLevelDecls.compactMap { ast.arena.decl($0) }
        let identity = try #require(declarations.compactMap { declaration -> FunDecl? in
            guard case let .funDecl(value) = declaration, context.interner.resolve(value.name) == "identity" else {
                return nil
            }
            return value
        }.first)

        #expect(identity.typeParams.first?.upperBounds.count == 1)
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0020" })
    }

    private func expectNestedPairBound(_ bound: TypeRefID, in ast: ASTModule, interner: StringInterner) throws {
        guard case let .named(boundPath, boundArguments, nullable) = try #require(ast.arena.typeRef(bound)) else {
            Issue.record("Expected a named outer bound")
            return
        }
        #expect(boundPath.map(interner.resolve) == ["Comparable"])
        #expect(boundArguments.count == 1)
        #expect(!nullable)
        guard case let .invariant(pairID) = try #require(boundArguments.first),
              case let .named(pairPath, pairArguments, pairNullable) = try #require(ast.arena.typeRef(pairID)) else {
            Issue.record("Expected the nested Pair type argument")
            return
        }
        #expect(pairPath.map(interner.resolve) == ["Pair"])
        #expect(pairArguments.count == 2)
        #expect(!pairNullable)
    }
}
#endif
