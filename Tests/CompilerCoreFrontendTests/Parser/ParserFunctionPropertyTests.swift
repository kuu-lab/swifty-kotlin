#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FunModifierAfterFunKeywordTests {
    @Test
    func rejectsModifierWrittenAfterFunKeyword() throws {
        let ctx = makeContextFromSource("""
        fun infix f(x: Int) = x
        fun main() { println(f(1)) }
        """)
        try runFrontend(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0002" }
        #expect(errors.count == 1)
        #expect(errors.first?.message == "Expecting '('.")
    }

    @Test
    func keepsValidInfixDeclaration() throws {
        let ctx = makeContextFromSource("""
        infix fun Int.f(x: Int) = this + x
        fun main() { println(1 f 2) }
        """)
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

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

@Suite
struct NamedDeclarationPrimaryConstructorTests {
    @Test(arguments: [
        "object O() {}",
        "object O(value: Int) {}",
        "interface I() {}",
        "interface I(value: Int) {}",
    ])
    func rejectsPrimaryConstructorParametersOnObjectsAndInterfaces(source: String) {
        let parsed = parse("\(source)\nfun after() = 1")

        #expect(parsed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0006"])
        #expect(parsed.arena.nodes.count { $0.kind == (source.hasPrefix("object") ? .objectDecl : .interfaceDecl) } == 1)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test(arguments: [
        "class C() {}",
        "class C(value: Int) {}",
        "class C constructor() {}",
    ])
    func acceptsPrimaryConstructorParametersOnClasses(source: String) {
        let parsed = parse(source)

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .classDecl } == 1)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("constructor()", true),
        ("constructor (", true),
        ("@A private @pkg.B<T>(1) actual constructor(val x: Int)", true),
        ("@A private constructor", false),
        ("@A constructor<T>()", false),
        ("@A `constructor`()", false),
        ("@A Other constructor()", false),
        ("private context(x: T) constructor()", false),
        ("@A @field: , constructor()", false),
        ("@A @B(1 constructor()", false),
        ("@A @B<T constructor()", false),
        ("private @A", false),
        ("()", false),
    ])
    func primaryConstructorHeaderLookaheadContracts(source: String, accepts: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(LeanParser.startsPrimaryConstructorHeader(parser) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func primaryConstructorLookaheadKeepsFollowingDeclarationSeparate() {
        let parsed = parse("""
        class Box @A private @B(1) constructor(val value: Int)
        fun next() = 0
        """)
        #expect(parsed.arena.nodes.filter { $0.kind == .classDecl }.count == 1)
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == 1)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("@A @pkg.Tag(1) private inline get(): List<T> = x", false, true),
        ("@A inline set(v) {}", false, true),
        ("private @A set", true, false),
        ("@A @field: , set", true, false),
        ("@A(1 get() = x", true, false),
        ("@A<T get() = x", true, false),
        ("get", true, true),
        ("get", false, false),
        ("private get", false, false),
        ("set;", true, true),
        ("set}", false, false),
        ("public inline set}", false, true),
        ("internal set\nnext", false, true),
        ("protected set next", false, false),
        ("inline set", false, false),
        ("get(): = x", false, true),
        ("get(): T\nfun next() = 1", true, false),
        ("get(): List<\nfun T> = x", false, true),
        ("`get`() = x", true, false),
    ])
    func propertyAccessorLookaheadContracts(source: String, allowsBodyless: Bool, accepts: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(parser.isPropertyAccessorStart(allowsBodyless: allowsBodyless) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func propertyAccessorLookaheadBudgetAndDeclarationEffects() {
        for (head, length, tail) in [("get(", 62, ") = x"), ("get(): ", 60, " = x")] {
            for delta in [0, 1] {
                let lexed = lex(head + String(repeating: "T ", count: length + delta) + tail)
                let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
                #expect(parser.isPropertyAccessorStart(allowsBodyless: false) == (delta == 0))
            }
        }
        let lexed = lex("get(): T\n@A fun next() = 1")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        #expect(!parser.isPropertyAccessorStart(allowsBodyless: false))
        #expect(parser.genuineDeclarationLookahead == [5: true, 7: true])
        #expect(parser.diagnostics.diagnostics.isEmpty)

        let long = lex("get(): T\n" + String(repeating: "private ", count: KotlinParser.declarationLookaheadWorkLimit)
            + "fun next() = 1")
        let bounded = KotlinParser(tokens: long.tokens, interner: long.interner, diagnostics: long.diagnostics)
        #expect(!bounded.isPropertyAccessorStart(allowsBodyless: false))
        #expect(bounded.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007"])
        #expect(bounded.diagnostics.diagnostics.first?.primaryRange
            == long.tokens[5 + KotlinParser.declarationLookaheadWorkLimit].range)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("get() = x", true),
        ("Int set(v) {}", true),
        ("Int get(nested(x)): T", true),
        ("get((x): T", false),
        ("get() next = x", false),
        ("get()", false),
        ("get next() = x", false),
        ("a.get() {}", false),
        ("a?.get() {}", false),
        ("a::get() {}", false),
        ("= get() {}", false),
        (", set(v) {}", false),
        ("(get() {}", false),
        ("{ set(v) {}", false),
        ("[ get() {}", false),
        ("return get() {}", false),
        ("context get() {}", false),
        ("get set(v) {}", false),
        ("a.get() {}; T get() = value", true),
        ("`get`() = x", false),
    ])
    func propertyTailAccessorContracts(source: String, accepts: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        let children = propertyTailChildren(parser, tokens: Array(lexed.tokens.dropLast()), interleave: true)
        let last = parser.lastConsumedToken
        #expect(parser.propertyTailContainsAccessorHeader(children) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == last)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func propertyTailAccessorUsesUnboundedMatchingParentheses() {
        let depth = KotlinParser.declarationLookaheadWorkLimit + 1
        let prefix = "get" + String(repeating: "(", count: depth) + "x"
        for missing in [0, 1] {
            let lexed = lex(prefix + String(repeating: ")", count: depth - missing) + " = x")
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            let children = propertyTailChildren(parser, tokens: Array(lexed.tokens.dropLast()), interleave: false)
            #expect(parser.propertyTailContainsAccessorHeader(children) == (missing == 0))
        }
    }

    private func propertyTailChildren(
        _ parser: KotlinParser, tokens: [Token], interleave: Bool
    ) -> [SyntaxChild] {
        let node = parser.arena.appendNode(kind: .statement, range: parser.invalidRange, [])
        return tokens.flatMap { token -> [SyntaxChild] in
            let child = SyntaxChild.token(parser.arena.appendToken(token))
            return interleave ? [.node(node), .token(TokenID(rawValue: -1)), child] : [child]
        }
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("field = 1", true),
        ("field\n: Int", true),
        ("`field` = 1", false),
        ("field == 1", false),
        ("field", false),
    ])
    func explicitBackingFieldStartContracts(source: String, accepts: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(LeanParser.isExplicitBackingFieldStart(parser) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func explicitBackingFieldsStayWithTheirOwnProperties() throws {
        let (ast, ctx) = try buildASTModule(from: """
        val inferred: Int
            field = 1
        val typed: Int
            field: Int = 2
        val ordinary: Int = 3
        """, includeStdlib: false)

        for name in ["inferred", "typed"] {
            let property = try #require(topLevelProperty(named: name, in: ast, interner: ctx.interner))
            let field = try #require(property.explicitBackingField)
            #expect(field.initializer != nil)
        }
        let ordinary = try #require(topLevelProperty(named: "ordinary", in: ast, interner: ctx.interner))
        #expect(ordinary.explicitBackingField == nil)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
    }
}
#endif
