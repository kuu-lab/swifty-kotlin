#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeRefParserTests {
    func assertAnnotatedFunctionTypeWithoutArguments(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let result = try #require(TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        ))
        #expect(result.consumed == lexed.tokens.count - 1)
        #expect(!lexed.diagnostics.hasError)
        guard case let .annotated(base, annotations) = arena.typeRef(result.ref) else {
            Issue.record("Expected an annotated type for \(source)")
            return
        }
        #expect(annotations.count == 1)
        #expect(annotations.first?.name == "C")
        #expect(annotations.first?.arguments.isEmpty == true)
        guard case .functionType = arena.typeRef(base) else {
            Issue.record("Expected a function type base for \(source)")
            return
        }
    }

    func assertAnnotatedFunctionTypeWithArgument(_ source: String, expectedArgument: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let result = try #require(TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        ))
        #expect(result.consumed == lexed.tokens.count - 1)
        #expect(!lexed.diagnostics.hasError)
        guard case let .annotated(base, annotations) = arena.typeRef(result.ref) else {
            Issue.record("Expected an annotated type for \(source)")
            return
        }
        #expect(annotations.count == 1)
        #expect(annotations.first?.name == "T")
        let argument = try #require(annotations.first?.arguments.first)
        #expect(argument == expectedArgument)
        guard case .functionType = arena.typeRef(base) else {
            Issue.record("Expected a function type base for \(source)")
            return
        }
    }

    func assertRejectedAnnotatedType(_ source: String) {
        let lexed = lex(source)
        let arena = ASTArena()
        let result = TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        )
        #expect(result == nil)
    }

    @Test
    func typedNamedTypeScanRetainsFlattenedPairOrderAndResults() throws {
        let cases: [([UInt64], Bool, Int, Bool, Int)] = [
            ([], false, 0, false, 0),
            ([1], false, 0, false, 0),
            ([1, 0], true, 1, false, 1),
            ([2, 0, 1, 0], false, 0, false, 0),
            ([1, 0, 2, 0, 1, 0, 2, 0, 1, 0], true, 5, false, 3),
            ([1, 0, 2, 0], true, 1, false, 1),
            ([1, 0, 4, 0, 4, 0], true, 2, true, 1),
            ([1, 0, 3, 4, 0, 0, 0, 0, 0, 0, 4, 0], true, 6, true, 1),
            ([1, 0, 3, 0, 4, 0], true, 1, false, 1),
        ]
        for (pairs, success, consumed, nullable, segments) in cases {
            let outcome = try #require(LeanParser.namedTypeScan(pairs: pairs))
            #expect(outcome.success == success)
            #expect(outcome.consumed == consumed)
            #expect(outcome.nullable == nullable)
            #expect(outcome.segments == segments)
        }
    }

    @Test(arguments: [
        "@C (() -> Unit)?",
        "@C (() -> Unit)",
        "@C ((() -> Unit))",
        "@C ((() -> Unit)?)",
        "@C ((Int) -> Int)",
        "@C ((Int) -> Int)?",
        "@C (((Int) -> Int)?)",
        "@C ((x: Int) -> Unit)",
        "@C ((@D Int) -> Unit)",
    ])
    func typeAnnotationBeforeParenthesizedTypeParses(_ source: String) throws {
        try assertAnnotatedFunctionTypeWithoutArguments(source)
    }

    @Test(arguments: [
        ("@T (\"a\") (() -> Unit)?", "\"a\""),
        ("@T (x = 1) ((Int) -> Int)", "x=1"),
    ])
    func typeAnnotationArgumentsBeforeParenthesizedTypeParse(_ source: String, expectedArgument: String) throws {
        try assertAnnotatedFunctionTypeWithArgument(source, expectedArgument: expectedArgument)
    }

    @Test
    func typeAnnotationArgumentListBeforeNamedTypeParses() throws {
        let lexed = lex("@T (\"a\") Int")
        let arena = ASTArena()
        let result = try #require(TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        ))
        #expect(result.consumed == lexed.tokens.count - 1)
        #expect(!lexed.diagnostics.hasError)
        guard case let .annotated(base, annotations) = arena.typeRef(result.ref) else {
            Issue.record("Expected an annotated type")
            return
        }
        #expect(annotations.count == 1)
        #expect(annotations.first?.name == "T")
        let argument = try #require(annotations.first?.arguments.first)
        #expect(argument == "\"a\"")
        guard case .named = arena.typeRef(base) else {
            Issue.record("Expected a named type base")
            return
        }
    }

    @Test(arguments: [
        "@C (Int)",
        "@C ((Int))",
        "@C (List<Int>)",
        "@C (List<() -> Unit>)",
    ])
    func typeAnnotationArgumentListWithoutFunctionTypeArrowIsNotAType(_ source: String) {
        assertRejectedAnnotatedType(source)
    }

    @Test(arguments: [
        "@C(() -> Unit)?",
        "@C(() -> Unit)",
    ])
    func typeAnnotationNoSpaceParenthesizedFunctionTypeIsRejected(_ source: String) {
        assertRejectedAnnotatedType(source)
    }

    @Test
    func annotatedParenthesizedTypesParseInDeclarationPositions() throws {
        let (_, ctx) = try buildASTModule(
            from: """
            annotation class C
            fun f(block: @C (() -> Unit)? = null): @C ((Int) -> Int)? = null
            class K {
                val p: @C ((Int) -> Int)? = null
                var q: List<@C (() -> Unit)?>? = null
            }
            typealias F = @C (() -> Unit)?
            """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code.hasPrefix("KSWIFTK-PARSE") })
    }
}

extension TypeRefParserTests {
    @Test
    func nullableGroupedFunctionPreservesAnnotationAndFunctionBinding() throws {
        let lexed = lex("context(C) suspend (@Outer(1) (@Inner(2) context(D) E.(P) -> R?))?")
        let arena = ASTArena()
        let root = try parseNullableType(lexed, in: arena)
        guard case let .annotated(outerBase, outer) = arena.typeRef(root),
              case let .annotated(innerBase, inner) = arena.typeRef(outerBase),
              case let .functionType(contexts, receiver, params, returnType, isSuspend, nullable) =
                  arena.typeRef(innerBase)
        else {
            Issue.record("Expected two annotation layers around the function")
            return
        }

        #expect(outer.map(\.name) == ["Outer"])
        #expect(outer.map(\.arguments) == [["1"]])
        #expect(inner.map(\.name) == ["Inner"])
        #expect(inner.map(\.arguments) == [["2"]])
        #expect(innerBase.rawValue < outerBase.rawValue)
        #expect(outerBase.rawValue < root.rawValue)
        #expect(isSuspend)
        #expect(nullable)
        #expect(contexts.map { arena.typeRef($0) } == [
            .named(path: [lexed.interner.intern("C")], args: [], nullable: false),
            .named(path: [lexed.interner.intern("D")], args: [], nullable: false),
        ])
        let receiverID = try #require(receiver)
        #expect(arena.typeRef(receiverID) == .named(path: [lexed.interner.intern("E")], args: [], nullable: false))
        #expect(params.map { arena.typeRef($0) } == [
            .named(path: [lexed.interner.intern("P")], args: [], nullable: false),
        ])
        #expect(arena.typeRef(returnType) == .named(path: [lexed.interner.intern("R")], args: [], nullable: true))
    }

    @Test(arguments: [
        ("(@A (() -> R))?", true, false),
        ("@A () -> R?", false, true),
    ])
    func nullableFunctionSuffixBindsToTheExpectedASTNode(
        _ source: String, functionNullable: Bool, returnNullable: Bool
    ) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let root = try parseNullableType(lexed, in: arena)
        guard case let .annotated(base, annotations) = arena.typeRef(root),
              case let .functionType(_, _, _, returnType, _, nullable) = arena.typeRef(base)
        else {
            Issue.record("Expected an annotated function type")
            return
        }
        #expect(annotations.map(\.name) == ["A"])
        #expect(nullable == functionNullable)
        #expect(arena.typeRef(returnType) == .named(
            path: [lexed.interner.intern("R")], args: [], nullable: returnNullable
        ))
    }

    @Test
    func repeatedNullableSuffixReusesLeafAndRewrapsAnnotations() throws {
        let lexed = lex("(@A(1) Outer<P>.Inner<Q>?)?")
        let arena = ASTArena()
        let root = try parseNullableType(lexed, in: arena, options: .expressionInline)
        let refs = arena.snapshot().typeRefs
        try #require(refs.count >= 2)
        guard case let .annotated(originalBase, originalAnnotations) = refs[refs.count - 2],
              case let .annotated(newBase, newAnnotations) = arena.typeRef(root),
              case let .qualifiedNamed(segments, nullable) = arena.typeRef(newBase)
        else {
            Issue.record("Expected a reused qualified type with a new annotation wrapper")
            return
        }
        #expect(newBase == originalBase)
        #expect(newAnnotations == originalAnnotations)
        #expect(root.rawValue == Int32(refs.count - 1))
        #expect(nullable)
        #expect(segments.map(\.name) == [lexed.interner.intern("Outer"), lexed.interner.intern("Inner")])
        #expect(segments.map { $0.args.count } == [1, 1])
    }

    @Test(arguments: [("(T?)?", 2, false), ("(T & Any)?", 3, true)])
    func nullableVariantReusesAnExistingNamedOrIntersectionID(_ source: String, expectedRefCount: Int, expectsIntersection: Bool) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let root = try parseNullableType(lexed, in: arena, options: .expressionInline)
        #expect(arena.snapshot().typeRefs.count == expectedRefCount)
        switch arena.typeRef(root) {
        case .named(_, _, true):
            #expect(!expectsIntersection)
            #expect(root.rawValue == 1)
        case let .intersection(parts):
            #expect(expectsIntersection)
            #expect(root.rawValue == 2)
            #expect(parts.map(\.rawValue) == [0, 1])
        default:
            Issue.record("Expected an existing nullable named type or intersection")
        }
    }

    private func parseNullableType(
        _ lexed: (tokens: [Token], interner: StringInterner, diagnostics: DiagnosticEngine),
        in arena: ASTArena,
        options: TypeRefParserCore.Options = .declaration
    ) throws -> TypeRefID {
        let result = try #require(TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: options,
            diagnostics: lexed.diagnostics
        ))
        #expect(result.consumed == lexed.tokens.count - 1)
        #expect(!lexed.diagnostics.hasError)
        return result.ref
    }
}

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
