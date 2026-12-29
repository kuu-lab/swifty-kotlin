@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ParserTypeArgumentBoundaryTests {}

extension ParserTypeArgumentBoundaryTests {
    @Test(arguments: [
        ("(T).name", nil as Int?, 4 as Int?), ("(T)?.name", nil, 4), ("(T)? .name", nil, 5),
        ("((T) -> U).name", nil, 8), ("(T).name", 3, 4), ("(T).name", 2, nil),
        ("(T).name", 0, nil), ("(T)", nil, nil), ("(T)?", nil, nil),
        ("(T", nil, nil), ("T.name", nil, nil), ("(T).", nil, 4),
    ])
    func parenthesizedReceiverStopsAfterSeparator(source: String, limit: Int?, expected: Int?) {
        let lexed = lex("anchor skip " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()

        let end = parser.offsetAfterParenthesizedReceiver(from: 1, maxDistance: limit)
        #expect(end == expected.map { $0 + 1 })
        #expect(parser.stream.index == 1)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension ParserTypeArgumentBoundaryTests {

    @Test
    func supertypeConstructorReportsEmptyArgumentsAtTheirCommas() throws {
        let source = "class Box : Base(,1,,2,)"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        #expect(box.superTypeEntries.first?.constructorArgs.count == 2)
        assertExpectedDiagnostics([.error("KSWIFTK-PARSE-0022", containing: "Expected an argument.", count: 2)],
                                  in: context)
        let commas = source.utf8.enumerated().compactMap { $0.element == UInt8(ascii: ",") ? $0.offset : nil }
        let reported = context.diagnosticsWithCode("KSWIFTK-PARSE-0022").compactMap { $0.primaryRange?.start.offset }
        #expect(reported == [commas[0], commas[2]])
    }
}

extension ParserTypeArgumentBoundaryTests {
    @Test(arguments: [
        ("Parent<(Int) -> String>", false, 0),
        ("(Int) -> String", false, 0),
        ("Parent<Int>.(String) -> Unit", false, 0),
        ("Parent<(Int) -> String>()", true, 0),
        ("Parent<(Int) -> String>(factory(1))", true, 1),
    ])
    func supertypeConstructorTailStartsAfterTheCompleteType(
        type: String, hasCall: Bool, argumentCount: Int
    ) throws {
        let (ast, context) = try buildASTModule(from: "class Box : \(type)", includeStdlib: false)
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let entry = try #require(box.superTypeEntries.first)
        #expect(box.superTypeEntries.count == 1)
        #expect(entry.hasConstructorCallSyntax == hasCall)
        #expect(entry.constructorArgs.count == argumentCount)
        assertExpectedDiagnostics([], in: context)
    }

}

#if canImport(Testing)
extension ParserTypeArgumentBoundaryTests {
    @Test
    func deeplyNestedTypeArgumentConsumptionKeepsFollowingToken() {
        let nesting = 10_000
        let source = String(repeating: "< ", count: nesting) + "T " + String(repeating: "> ", count: nesting) + "tail"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        let node = parser.parseTypeArguments()

        #expect(parser.arena.node(node).kind == .typeArgs)
        #expect(parser.stream.index == nesting * 2 + 1)
        #expect(parser.stream.peek() == lexed.tokens[lexed.tokens.count - 2])
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}
#endif

extension ParserTypeArgumentBoundaryTests {
    @Test(arguments: ["context", "context(receiver: R)"])
    func unclosedTypeArgumentsPreserveModifierBeforeContext(context: String) {
        let lexed = lex("<T\nprivate \(context)\nfun next() {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.modifierDeclarationLookahead[2] = false
        _ = parser.parseTypeArguments()

        #expect(parser.stream.index == 2)
        #expect(parser.stream.peek().kind == .keyword(.private))
        #expect(parser.modifierDeclarationLookahead == [2: false])
        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0005"])
        #expect(lexed.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[2].range)
    }

    @Test
    func bareContextWithoutOpeningParenthesisRemainsInTypeArguments() {
        let lexed = lex("<T\ncontext?>")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseTypeArguments()

        #expect(parser.stream.atEOF())
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["class", "private class"])
    func unclosedTypeArgumentsLeaveFollowingClassAtTheBoundary(declaration: String) {
        let lexed = lex("<T\n\(declaration) Next {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseTypeArguments()

        #expect(parser.stream.index == 2)
        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0005"])
        #expect(lexed.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[2].range)
    }
}

#if canImport(Testing)
extension ParserTypeArgumentBoundaryTests {

    @Test
    func typeArgumentLookaheadBudgetAndCache() throws {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lexed = lex("<T\n" + String(repeating: "private ", count: limit) + "T>")
        let modifierStart = 2
        let afterModifiers = modifierStart + limit
        try #require(lexed.tokens.indices.contains(afterModifiers))

        let uncached = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        _ = uncached.parseTypeArguments()
        #expect(uncached.stream.index == modifierStart)
        #expect(uncached.typeArgumentModifierLookahead.count == limit)
        #expect(uncached.typeArgumentModifierLookahead[afterModifiers - 1] == true)
        let budgetDiagnostic = uncached.diagnostics.diagnostics.first { $0.code == "KSWIFTK-PARSE-0007" }
        #expect(budgetDiagnostic?.primaryRange == lexed.tokens[afterModifiers].range)
        #expect(uncached.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0005"])

        let cached = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        cached.typeArgumentModifierLookahead[afterModifiers] = false
        _ = cached.parseTypeArguments()
        #expect(cached.stream.atEOF())
        #expect(cached.typeArgumentModifierLookahead.count == limit + 1)
        #expect(cached.typeArgumentModifierLookahead[modifierStart] == false)
        #expect(cached.diagnostics.diagnostics.isEmpty)

        let annotation = lex("<T\n" + String(repeating: "@A ", count: limit + 1) + "T>")
        let annotated = KotlinParser(
            tokens: annotation.tokens, interner: annotation.interner, diagnostics: annotation.diagnostics
        )
        _ = annotated.parseTypeArguments()
        #expect(annotated.stream.index == modifierStart)
        #expect(annotation.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0005"])
        let excessiveAnnotation = try #require(annotation.tokens.dropFirst(modifierStart + limit * 2).first)
        #expect(annotation.diagnostics.diagnostics.first?.primaryRange == excessiveAnnotation.range)
    }
}
#endif

#if canImport(Testing)
@Suite
struct TypeQualifierMemberAccessParsingTests {
    @Test(arguments: [
        "G<Int>.GI()", "G<Int>.GI", "A<B>.C",
        "Outer<Int>.Inner.Deeper()", "G<List<Int>>.N(1)",
    ])
    func typeArgumentQualifierParsesAsMemberAccess(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let exprID = try #require(parser.parse())
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(parser.current() == nil)
        guard case .memberCall = arena.expr(exprID) else {
            Issue.record("Expected a member call/access.")
            return
        }
        let marked = arena.snapshot().typeQualifierCallExpressions
        #expect(marked.count == 1)
        let receiver = try #require(marked.first)
        guard case let .call(_, typeArgs, args, _) = arena.expr(receiver) else {
            Issue.record("Expected the qualifier to carry its type arguments.")
            return
        }
        #expect(!typeArgs.isEmpty)
        #expect(args.isEmpty)

        let encoded = try JSONEncoder().encode(arena.snapshot())
        let restored = ASTArena(snapshot: try JSONDecoder().decode(ASTArenaSnapshot.self, from: encoded))
        #expect(restored.isTypeQualifierCall(receiver))
    }

    @Test
    func qualifiedConstructorCallKeepsExplicitCallMarker() throws {
        let lexed = lex("G<Int>.GI()")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let exprID = try #require(parser.parse())
        guard case .memberCall = arena.expr(exprID) else {
            Issue.record("Expected a member call.")
            return
        }
        #expect(arena.isExplicitCall(exprID))
        let bare = lex("G<Int>.GI")
        let bareArena = ASTArena()
        let bareParser = BuildASTPhase.ExpressionParser(
            tokens: bare.tokens.dropLast(), interner: bare.interner,
            astArena: bareArena, diagnostics: bare.diagnostics
        )
        let bareID = try #require(bareParser.parse())
        guard case .memberCall = bareArena.expr(bareID) else {
            Issue.record("Expected a member access.")
            return
        }
        #expect(!bareArena.isExplicitCall(bareID))
    }

    @Test(arguments: ["a.b<T>.c", "pkg.G<Int>.GI()"])
    func multiSegmentQualifierKeepsMemberTypeArguments(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let exprID = try #require(parser.parse())
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(parser.current() == nil)
        guard case let .memberCall(receiver, _, _, _, _) = arena.expr(exprID) else {
            Issue.record("Expected a member access.")
            return
        }
        guard case let .memberCall(_, _, typeArgs, _, _) = arena.expr(receiver) else {
            Issue.record("Expected the inner qualifier to stay a member call.")
            return
        }
        #expect(typeArgs.count == 1)
        #expect(arena.snapshot().typeQualifierCallExpressions.isEmpty)
    }

    @Test(arguments: [
        "a < b", "a < b > c", "a > b", "f<Int>()", "f<Int> { 1 }",
        "Box<String>::echo", "g<Int>() + h<Int>()", "list[0] < x",
    ])
    func ordinaryExpressionsAcquireNoTypeQualifierCalls(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        _ = try #require(parser.parse())
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(parser.current() == nil)
        #expect(arena.snapshot().typeQualifierCallExpressions.isEmpty)
    }

    @Test
    func innerClassQualifiedConstructorParsesWithoutError() throws {
        let source = """
        class G<T> { inner class GI }
        fun main() { G<Int>.GI() }
        """
        let (_, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code.hasPrefix("KSWIFTK-PARSE")
        })
    }

    @Test
    func nestedClassQualifiedConstructorResolves() throws {
        let source = """
        class G<T> { class N(val v: Int) }
        fun main() { val x = G<Int>.N(7) }
        """
        let (_, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.severity == .error
        })
    }
}
#endif

#if canImport(Testing)
@Suite
struct FunctionReturnTypeNewlineTests {
    @Test(arguments: [
        "fun f()\n    : Int { return 1 }",
        "class C {\n    fun f()\n        : Int { return 1 }\n}",
        "class R\nfun R.unique()\n    : R { return this }",
        "class R\nfun R.unique()\n    : R = this",
        "class Box<A>(val a: A)\nfun <T> Box<T>.unique()\n    : Box<T> { return this }",
        "class Box<A, B, C>(val a: A)\nfun <T, E, V> Box<List<T>, E, V>.unique()\n    : Box<Set<T>, E, V> { return this as Box<Set<T>, E, V> }",
        "class C {\n    fun <T> List<T>.size2()\n        : Int { return 2 }\n}",
        "class Box<A>(val a: A)\nfun <T> Box<T>.unique()\n    : Box<T>\n    where T : Any { return this }",
        "class R\nval R.x\n    : Int\n    get() = 1",
        "class R\nval R.x\n    : Int = 1",
        "val x\n    : Int\n    by lazy { 1 }",
        "val x by object\n    : D { }",
    ])
    func newlineTypeColonParses(source: String) {
        let parsed = parse(source)

        #expect(parsed.diagnostics.diagnostics.isEmpty,
                "Unexpected diagnostics: \(parsed.diagnostics.diagnostics)")
    }

    @Test
    func genericExtensionReceiverKeepsReturnTypeAndBody() throws {
        let (ast, ctx) = try buildASTModule(from: """
        class Box<A, B, C>(val a: A)
        fun <T, EachT, ValueT> Box<List<T>, EachT, ValueT>.unique()
                : Box<Set<T>, EachT, ValueT> {
            return this as Box<Set<T>, EachT, ValueT>
        }
        fun after() = 1
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let unique = try #require(firstFunDecl(named: "unique", in: ast, interner: ctx.interner))
        #expect(unique.returnType != nil)
        #expect(unique.body != .unit)
        _ = try #require(firstFunDecl(named: "after", in: ast, interner: ctx.interner))
    }

    @Test
    func extensionPropertyKeepsDeclaredType() throws {
        let (ast, ctx) = try buildASTModule(from: """
        class R
        val R.x
            : Int
            get() = 1
        """, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let property = try #require(ast.arena.declarations().compactMap { decl -> PropertyDecl? in
            guard case let .propertyDecl(property) = decl,
                  ctx.interner.resolve(property.name) == "x" else { return nil }
            return property
        }.first)
        #expect(property.type != nil)
    }

    @Test
    func colonAfterExpressionBodyIsNotAbsorbed() {
        let parsed = parse("""
        fun f() = 1
            : Int
        """)

        #expect(parsed.arena.node(parsed.root).kind == .script)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
        #expect(parsed.arena.nodes.contains { $0.kind == .statement })
    }

    @Test
    func colonAfterDelegationByIsNotAbsorbed() {
        let parsed = parse("""
        val x by foo()
            : Int
        """)

        #expect(parsed.arena.node(parsed.root).kind == .script)
        #expect(parsed.arena.nodes.contains { $0.kind == .propertyDecl })
        #expect(parsed.arena.nodes.contains { $0.kind == .statement })
    }

    @Test
    func followingDeclarationIsNotAbsorbed() {
        let parsed = parse("""
        class R
        fun R.unique()
            : R {
            return this
        }
        fun after() = 1
        """)

        #expect(parsed.diagnostics.diagnostics.isEmpty,
                "Unexpected diagnostics: \(parsed.diagnostics.diagnostics)")
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 2)
        #expect(parsed.arena.nodes.count { $0.kind == .classDecl } == 1)
    }
}

@Suite
struct FunctionTypeParameterListNewlineTests {
    @Test(arguments: [
        "fun <T,\n    P> f(x: P): T = TODO()",
        "fun <\n    T,\n    P\n> f(x: P): T = TODO()",
        "fun <T, P\n> f(x: P): T = TODO()",
        "fun <T,> f(x: T) = x",
        "fun <T : Any,> f(x: T) = x",
        "fun <T, P,> f(x: P): T = TODO()",
        "fun <\n    T,\n    P,\n> f(x: P): T = TODO()",
        "interface Store\nfun <K : Any, N : Any, L : Any, O : Any,> Store.from(): Store = this",
        "interface DIA\ninline fun <\n    T,\n    reified P1,\n> DIA.new(p: P1): T = TODO()",
        "class Box<T,\n    out P> { }",
        "class Box<T,\n    in P> { }",
        "annotation class A\nfun <T,\n    @A P> f(x: P): T = TODO()",
        "annotation class A\nfun <T,\n    @A(1)\n    P> f(x: P): T = TODO()",
        "annotation class A\nclass Box<T,\n    @A P> { }",
        "fun <T,\n    P,> f(x: P): T where P : Any = TODO()",
    ])
    func multilineTypeParameterListParses(source: String) {
        let parsed = parse(source)

        #expect(parsed.diagnostics.diagnostics.isEmpty,
                "Unexpected diagnostics: \(parsed.diagnostics.diagnostics)")
        #expect(parsed.arena.nodes.contains { $0.kind == .typeArgs })
    }

    @Test(arguments: [
        "class Box<T,> { }",
        "interface Store<K : Any,> { }",
        "typealias PairBox<A,> = Int",
        "enum class Entry<T,> { A }",
    ])
    func trailingCommaTypeParametersParseForOtherDeclarations(source: String) {
        let parsed = parse(source)

        #expect(parsed.diagnostics.diagnostics.isEmpty,
                "Unexpected diagnostics: \(parsed.diagnostics.diagnostics)")
        #expect(parsed.arena.nodes.contains { $0.kind == .typeArgs })
    }

    @Test(arguments: [
        "fun <> f(x: Int) = x",
        "fun <,T> f(x: T) = x",
        "fun <T,,U> f(x: T) = x",
        "fun <T,,> f(x: T) = x",
        "fun <in> f(x: Int) = x",
        "fun <T, in> f(x: T) = x",
        "fun <T, out> f(x: T) = x",
    ])
    func malformedTypeParameterListsStayRejected(source: String) {
        let parsed = parse(source)

        #expect(parsed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0002" },
                "Expected KSWIFTK-PARSE-0002 for `\(source)`: \(parsed.diagnostics.diagnostics)")
    }

    @Test
    func annotationOnNewLineStillEndsUnterminatedList() {
        let parsed = parse("""
        annotation class A
        fun <T
            @A
            fun g() {}
        fun after() = 1
        """)

        #expect(parsed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0005" })
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 3)
    }

    @Test
    func annotatedDeclarationModifierStillEndsUnterminatedList() {
        let parsed = parse("""
        annotation class A
        fun <T
            @A
            private val x = 1
        """)

        #expect(parsed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0005" })
        #expect(parsed.arena.nodes.count { $0.kind == .propertyDecl } == 1)
    }

    @Test
    func hardKeywordStillEndsUnterminatedList() {
        let parsed = parse("""
        fun <T
        class C {}
        fun after() = 1
        """)

        #expect(parsed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0005" })
        #expect(parsed.arena.nodes.count { $0.kind == .classDecl } == 1)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 2)
    }
}
#endif
