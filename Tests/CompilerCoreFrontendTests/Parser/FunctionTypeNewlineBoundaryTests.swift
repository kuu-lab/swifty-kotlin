#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
