#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite("TypeRefParser")
struct TypeRefParserTests {
    @Test(arguments: [
        "T?.() -> Int", "T? .() -> Int", "T.() -> Int",
        "suspend T?.() -> Int", "suspend T? .() -> Int", "suspend T.() -> Int",
        "kotlin.collections.List<T>?.() -> Int",
        "suspend kotlin.collections.List<T>?.() -> Int",
        "(T?).() -> Int", "(T)?.() -> Int", "(T)? .() -> Int",
        "suspend (T?).() -> Int", "suspend (T)?.() -> Int",
    ])
    func receiverFunctionTypePreservesNullability(_ source: String) throws {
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
        try checkReceiverFunctionType(result.ref, in: arena, source: source)
    }

    @Test(arguments: [
        "T?.() -> Int", "T? .() -> Int", "T.() -> Int",
        "suspend T?.() -> Int", "suspend T? .() -> Int", "suspend T.() -> Int",
        "kotlin.collections.List<T>?.() -> Int", "(T?).() -> Int", "(T)?.() -> Int",
        "suspend (T?).() -> Int", "suspend (T)?.() -> Int",
    ])
    func explicitReceiverFunctionTypeArgumentIsNotAComparison(_ type: String) throws {
        for source in ["makeIt<\(type)>({ 1 })", "makeIt<\(type)> { 1 }"] {
            let lexed = lex(source)
            let arena = ASTArena()
            let parser = BuildASTPhase.ExpressionParser(
                tokens: lexed.tokens.dropLast(),
                interner: lexed.interner,
                astArena: arena,
                diagnostics: lexed.diagnostics
            )
            let expr = try #require(parser.parse())
            guard case let .call(callee, typeArgs, args, _) = arena.expr(expr) else {
                Issue.record("Expected an explicit generic call for \(source)")
                continue
            }
            guard case let .nameRef(name, _) = arena.expr(callee) else {
                Issue.record("Expected makeIt as the callee")
                continue
            }
            #expect(name == lexed.interner.intern("makeIt"))
            #expect(typeArgs.count == 1)
            #expect(args.count == 1)
            #expect(parser.current() == nil)
            #expect(!lexed.diagnostics.hasError)
            try checkReceiverFunctionType(try #require(typeArgs.first), in: arena, source: type)
        }
    }

    @Test(arguments: ["makeIt < value", "makeIt < value?.read()"])
    func failedTypeArgumentLookaheadPreservesComparison(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )
        let expr = try #require(parser.parse())
        guard case .binary(.lessThan, _, _, _) = arena.expr(expr) else {
            Issue.record("Expected a less-than comparison")
            return
        }
        #expect(parser.current() == nil)
        #expect(!lexed.diagnostics.hasError)
        if source.contains("?.") {
            #expect(arena.exprs.contains { if case .safeMemberCall = $0 { true } else { false } })
        }
    }

    @Test(arguments: [
        ("(Int) -> String", 2, 5),
        ("(Int) String", 2, 3),
        ("(Int)? -> String", 2, 4),
    ])
    func functionTypeHeaderPreservesArrowBranchAndStopPositions(
        _ source: String, closeParen: Int, consumed: Int
    ) throws {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let header = try #require(LeanParser.functionTypeParenHeader(
            in: tokens,
            from: 0,
            diagnostics: lexed.diagnostics
        ))
        let parsed = TypeRefParserCore.parseTypeRefPrefix(
            tokens[...],
            interner: lexed.interner,
            astArena: ASTArena(),
            options: .declaration,
            diagnostics: lexed.diagnostics
        )

        if tokens.indices.contains(closeParen + 1), tokens[closeParen + 1].kind == .symbol(.arrow) {
            #expect(header == .function(closeParen: closeParen))
        } else {
            #expect(header == .grouped(closeParen: closeParen))
        }
        #expect(parsed?.consumed == consumed)
        #expect(!lexed.diagnostics.hasError)
    }

    @Test(arguments: ["(Int) -> String", "(Int)? -> String"])
    func functionTypesDisabledRejectArrowAfterGroupedType(_ source: String) {
        let lexed = lex(source)
        let result = TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            options: makeOptions(allowFunctionType: false),
            diagnostics: lexed.diagnostics
        )

        #expect(result == nil)
        #expect(!lexed.diagnostics.hasError)
    }

    @Test
    func unterminatedFunctionTypeHeaderKeepsLegacyRejection() throws {
        let lexed = lex("(Int")
        let tokens = Array(lexed.tokens.dropLast())
        let header = try #require(LeanParser.functionTypeParenHeader(
            in: tokens,
            from: 0,
            diagnostics: lexed.diagnostics
        ))
        let parsed = TypeRefParserCore.parseTypeRefPrefix(
            tokens[...],
            interner: lexed.interner,
            astArena: ASTArena(),
            options: .declaration,
            diagnostics: lexed.diagnostics
        )

        #expect(header == .unterminated)
        #expect(parsed == nil)
        #expect(!lexed.diagnostics.hasError)
    }

    @Test(arguments: [
        ("suspend context(C) (Int) -> String", true, false),
        ("context(C) suspend (Int) -> String", true, false),
        ("context(C) E.() -> Unit", false, true),
    ])
    func leanFunctionTypePrefixPreservesContextSuspendAndReceiver(
        _ source: String, isSuspend: Bool, hasReceiver: Bool
    ) throws {
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let prefix = try #require(LeanParser.functionTypePrefix(
            in: tokens,
            from: 0,
            diagnostics: lexed.diagnostics
        ))
        let arena = ASTArena()
        let parsed = try #require(TypeRefParserCore.parseTypeRefPrefix(
            tokens[...],
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        ))

        #expect(prefix.kind == (hasReceiver ? .receiver : .parenthesized))
        #expect(parsed.consumed == tokens.count)
        #expect(!lexed.diagnostics.hasError)
        guard case let .functionType(contextReceivers, receiver, _, _, actualSuspend, _) = arena.typeRef(parsed.ref) else {
            Issue.record("Expected a function type for \(source)")
            return
        }
        #expect(contextReceivers.count == 1)
        #expect((receiver != nil) == hasReceiver)
        #expect(actualSuspend == isSuspend)
    }

    @Test
    func classPropertyInitializerRetainsExplicitReceiverFunctionType() throws {
        let (ast, ctx) = try buildASTModule(
            from: KotlinSourceFixtures.genericClassPropertyInitializerTypeArgument,
            includeStdlib: false
        )
        let property = try #require(memberProperty(named: "instance", ofClass: "P", in: ast, interner: ctx.interner))
        let initializer = try #require(property.initializer)
        guard case let .call(_, typeArgs, _, _) = ast.arena.expr(initializer) else {
            Issue.record("Expected a call initializer, not a comparison")
            return
        }
        #expect(!ctx.diagnostics.hasError)
        #expect(typeArgs.count == 1)
        try checkReceiverFunctionType(try #require(typeArgs.first), in: ast.arena, source: "T?.() -> Int")
    }

    @Test(arguments: [
        "val x: Int! = 1",
        "fun f(x: Int!) {}",
    ])
    func platformTypeSuffixIsRejectedInSource(_ source: String) throws {
        let (_, ctx) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0024"
        }

        #expect(diagnostics.count == 1)
        #expect(diagnostics.first?.severity == .error)
    }

    @Test
    func nullableTypeSuffixRemainsAcceptedInSource() throws {
        let (_, ctx) = try buildASTModule(from: "val x: Int? = null", includeStdlib: false)

        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0024" })
    }

    @Test(arguments: [
        "@C (navigator: Int) -> Unit",
        "@C () -> Unit",
        "@C (Int) -> Unit",
        "@C suspend () -> Unit",
        "@C (f: (Int) -> Int) -> Unit",
    ])
    func typeAnnotationFollowedByFunctionTypeParses(_ source: String) throws {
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

    @Test(arguments: [
        ("@T (\"a\") () -> Unit", "\"a\""),
        ("@T (x = 1) () -> Unit", "x=1"),
    ])
    func typeAnnotationArgumentListBeforeFunctionTypeParses(_ source: String, expectedArgument: String) throws {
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

    @Test
    func typeAnnotationBeforeValParameterFunctionTypeParses() throws {
        let lexed = lex("@T (val x: Int) -> Unit")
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
        #expect(annotations.first?.arguments.isEmpty == true)
        guard case .functionType = arena.typeRef(base) else {
            Issue.record("Expected a function type base")
            return
        }
    }

    @Test(arguments: [
        ("AC", "@C (navigator: Int) -> Unit"),
        ("D", "(@C () -> Unit)?"),
        ("E", "@C suspend () -> Unit"),
    ])
    func annotatedTypeIsAcceptedAsTypeAliasRightHandSide(
        _ aliasName: String, _ rhs: String
    ) throws {
        let (ast, ctx) = try buildASTModule(
            from: "annotation class C\ntypealias \(aliasName) = \(rhs)",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0061" })
        let typeAlias = try #require(firstTypeAliasDecl(named: aliasName, in: ast, interner: ctx.interner))
        guard let underlying = typeAlias.underlyingType,
              case let .annotated(base, _) = ast.arena.typeRef(underlying)
        else {
            Issue.record("Expected the alias RHS to be an annotated type")
            return
        }
        guard case .functionType = ast.arena.typeRef(base) else {
            Issue.record("Expected a function type under the annotation")
            return
        }
    }

    @Test(arguments: [
        "@T (\"a\") -> Unit",
        "@T(\"a\") -> Unit",
        "@C(navigator: Int) -> Unit",
        "@C() -> Unit",
    ])
    func typeAnnotationArgumentListFollowedByArrowIsRejected(_ source: String) {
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

    @Test(arguments: [
        ("suspend @C () -> Unit", "C"),
        ("suspend @C (Int) -> Unit", "C"),
        ("suspend @C Int.() -> Unit", "C"),
        ("suspend @C Int?.() -> Unit", "C"),
        ("suspend @T(\"a\") () -> Unit", "T"),
    ])
    func suspendModifierFollowedByTypeAnnotationParses(_ source: String, annotationName: String) throws {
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
        #expect(annotations.first?.name == annotationName)
        guard case let .functionType(_, _, _, _, isSuspend, _) = arena.typeRef(base) else {
            Issue.record("Expected a function type base for \(source)")
            return
        }
        #expect(isSuspend)
    }

    @Test
    func suspendModifierBetweenTypeAnnotationsParses() throws {
        let lexed = lex("@C suspend @D () -> Unit")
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
        guard case let .annotated(inner, outerAnnotations) = arena.typeRef(result.ref) else {
            Issue.record("Expected an annotated type")
            return
        }
        #expect(outerAnnotations.first?.name == "C")
        guard case let .annotated(base, innerAnnotations) = arena.typeRef(inner) else {
            Issue.record("Expected a nested annotated type")
            return
        }
        #expect(innerAnnotations.first?.name == "D")
        guard case let .functionType(_, _, _, _, isSuspend, _) = arena.typeRef(base) else {
            Issue.record("Expected a function type base")
            return
        }
        #expect(isSuspend)
    }

    @Test(arguments: [
        "suspend @C Int",
        "suspend @C() -> Unit",
        "suspend @C(Int) -> Unit",
    ])
    func suspendModifierFollowedByNonFunctionTypeAnnotationIsRejected(_ source: String) {
        let lexed = lex(source)
        let arena = ASTArena()
        let result = TypeRefParserCore.parseTypeRefPrefix(
            lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            options: .declaration,
            diagnostics: lexed.diagnostics
        )
        #expect(result == nil || result!.consumed < lexed.tokens.count - 1)
    }

    private func checkReceiverFunctionType(_ ref: TypeRefID, in arena: ASTArena, source: String) throws {
        guard case let .functionType(_, receiver, params, returnType, isSuspend, nullable) = arena.typeRef(ref) else {
            Issue.record("Expected a receiver function type for \(source)")
            return
        }
        #expect(params.isEmpty)
        #expect(!nullable)
        #expect(isSuspend == source.hasPrefix("suspend "))
        guard case let .named(_, _, receiverNullable) = arena.typeRef(try #require(receiver)) else {
            Issue.record("Expected a named receiver")
            return
        }
        #expect(receiverNullable == source.contains("?"))
        guard case let .named(_, _, returnNullable) = arena.typeRef(returnType) else {
            Issue.record("Expected a named return type")
            return
        }
        #expect(!returnNullable)
    }

    @Test("Deeply nested function types report a diagnostic instead of recursing")
    func testDeeplyNestedFunctionTypeReportsDepthDiagnostic() {
        let interner = StringInterner()
        let arena = ASTArena()
        let diagnostics = DiagnosticEngine()

        let intName = interner.intern("Int")
        let depth = TypeRefParserCore.maxRecursionDepth + 1
        let tokens = makeFunctionTypeTokens(depth: depth, intName: intName)

        let result = TypeRefParserCore.parseTypeRefPrefix(
            tokens[...],
            interner: interner,
            astArena: arena,
            options: makeOptions(allowFunctionType: true),
            diagnostics: diagnostics
        )

        #expect(result == nil)
        #expect(diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-TYPE-DEPTH" })
    }

    @Test("Function types at the recursion limit still parse")
    func testFunctionTypeAtDepthLimitParses() {
        let interner = StringInterner()
        let arena = ASTArena()
        let diagnostics = DiagnosticEngine()

        let intName = interner.intern("Int")
        let depth = TypeRefParserCore.maxRecursionDepth
        let tokens = makeFunctionTypeTokens(depth: depth, intName: intName)

        let result = TypeRefParserCore.parseTypeRefPrefix(
            tokens[...],
            interner: interner,
            astArena: arena,
            options: makeOptions(allowFunctionType: true),
            diagnostics: diagnostics
        )

        #expect(result != nil)
        #expect(!diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-TYPE-DEPTH" })
    }

    @Test("Function type parameters with documentation labels still parse")
    func testLabeledFunctionTypeParametersParse() {
        let interner = StringInterner()
        let arena = ASTArena()
        let diagnostics = DiagnosticEngine()

        let accName = interner.intern("acc")
        let charName = interner.intern("Char")
        let valueKeyword = Keyword.value

        let tokens: [Token] = [
            makeToken(kind: .symbol(.lParen), start: 0, end: 1),
            makeToken(kind: .identifier(accName), start: 1, end: 4),
            makeToken(kind: .symbol(.colon), start: 4, end: 5),
            makeToken(kind: .identifier(charName), start: 5, end: 9),
            makeToken(kind: .symbol(.comma), start: 9, end: 10),
            makeToken(kind: .keyword(valueKeyword), start: 10, end: 15),
            makeToken(kind: .symbol(.colon), start: 15, end: 16),
            makeToken(kind: .identifier(charName), start: 16, end: 20),
            makeToken(kind: .symbol(.rParen), start: 20, end: 21),
            makeToken(kind: .symbol(.arrow), start: 21, end: 23),
            makeToken(kind: .identifier(charName), start: 23, end: 27),
        ]

        let result = TypeRefParserCore.parseTypeRefPrefix(
            tokens[...],
            interner: interner,
            astArena: arena,
            options: makeOptions(allowFunctionType: true, allowKeywordIdentifiers: true),
            diagnostics: diagnostics
        )

        #expect(result != nil)
        #expect(diagnostics.diagnostics.isEmpty)
        let typeRef = arena.typeRef(result!.ref)
        guard case .functionType(_, _, let params, _, _, _) = typeRef else {
            Issue.record("Parsed type was not a function type")
            return
        }
        #expect(params.count == 2)
    }

    @Test("Shallow nested generic types still parse successfully")
    func testShallowNestedGenericTypeParses() {
        let interner = StringInterner()
        let arena = ASTArena()
        let diagnostics = DiagnosticEngine()

        let listName = interner.intern("List")
        let intName = interner.intern("Int")

        let tokens: [Token] = [
            makeToken(kind: .identifier(listName), start: 0, end: 1),
            makeToken(kind: .symbol(.lessThan), start: 1, end: 2),
            makeToken(kind: .identifier(listName), start: 2, end: 3),
            makeToken(kind: .symbol(.lessThan), start: 3, end: 4),
            makeToken(kind: .identifier(intName), start: 4, end: 5),
            makeToken(kind: .symbol(.greaterThan), start: 5, end: 6),
            makeToken(kind: .symbol(.greaterThan), start: 6, end: 7),
        ]

        let result = TypeRefParserCore.parseTypeRefPrefix(
            tokens[...],
            interner: interner,
            astArena: arena,
            options: makeOptions(allowFunctionType: false),
            diagnostics: diagnostics
        )

        #expect(result != nil)
        #expect(diagnostics.diagnostics.isEmpty)
    }

    private func makeOptions(
        allowFunctionType: Bool,
        allowKeywordIdentifiers: Bool = false
    ) -> TypeRefParserCore.Options {
        TypeRefParserCore.Options(
            allowQualifiedPath: true,
            allowFunctionType: allowFunctionType,
            allowKeywordIdentifiers: allowKeywordIdentifiers,
            reserveVarianceKeywords: false,
            allowTypeAnnotations: false
        )
    }

    private func makeFunctionTypeTokens(depth: Int, intName: InternedString) -> [Token] {
        var tokens: [Token] = []
        var offset = 0
        for _ in 0..<depth {
            tokens.append(makeToken(kind: .symbol(.lParen), start: offset, end: offset + 1))
            offset += 1
            tokens.append(makeToken(kind: .symbol(.rParen), start: offset, end: offset + 1))
            offset += 1
            tokens.append(makeToken(kind: .symbol(.arrow), start: offset, end: offset + 2))
            offset += 2
        }
        tokens.append(makeToken(kind: .identifier(intName), start: offset, end: offset + 1))
        return tokens
    }
}
#endif
