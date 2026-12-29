#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct ContextualKeywordParameterNameTests {
    private func buildAST(from source: String) throws -> (ASTModule, CompilationContext) {
        try buildASTModule(from: source, includeStdlib: false)
    }

    @Test
    func testModifierKeywordsRemainDeclarationNames() throws {
        let source = """
        package demo
        open class Base
        class inner(val x: Int) : Base()
        object sealed
        interface operator
        typealias override = Int
        """
        let (ast, ctx) = try buildAST(from: source)

        let innerClass = try #require(firstClassDecl(named: "inner", in: ast, interner: ctx.interner))
        #expect(innerClass.superTypeEntries.count == 1)
        #expect(firstObjectDecl(named: "sealed", in: ast, interner: ctx.interner) != nil)
        #expect(firstInterfaceDecl(named: "operator", in: ast, interner: ctx.interner) != nil)
        #expect(firstTypeAliasDecl(named: "override", in: ast, interner: ctx.interner) != nil)
    }

    @Test
    func testMultilineParameterNameStartingWithModifierKeywordKeepsGroupBalanced() throws {
        let source = """
        package demo
        fun makeIt(
            inner: Int,
            tag: Int
        ): Int = inner + tag
        """
        let (ast, ctx) = try buildAST(from: source)
        let funDecl = try #require(firstFunDecl(named: "makeIt", in: ast, interner: ctx.interner))

        #expect(funDecl.valueParams.map(\.name) == ["inner", "tag"].map(ctx.interner.intern))
    }

    @Test
    func testOutParameterNameIsNotReservedAsVariance() throws {
        let source = """
        package demo
        fun read(out: Int): Int = out
        """
        let (ast, ctx) = try buildAST(from: source)
        let funDecl = try #require(firstFunDecl(named: "read", in: ast, interner: ctx.interner))

        #expect(funDecl.valueParams.map(\.name) == [ctx.interner.intern(SoftKeyword.out.rawValue)])
    }

    @Test
    func testFunctionParameterNamedInnerIsNotDropped() throws {
        let source = """
        package demo
        fun makeIt(inner: Int, tag: Int): Int = inner + tag
        """
        let (ast, ctx) = try buildAST(from: source)
        let funDecl = try #require(firstFunDecl(named: "makeIt", in: ast, interner: ctx.interner))

        #expect(funDecl.valueParams.map(\.name) == ["inner", "tag"].map(ctx.interner.intern))
    }

    @Test
    func testDataClassConstructorParameterNamedInnerIsNotDropped() throws {
        let source = """
        package demo
        data class Holder(val inner: Int, val tag: Int)
        """
        let (ast, ctx) = try buildAST(from: source)
        let classDecl = try #require(firstClassDecl(named: "Holder", in: ast, interner: ctx.interner))

        #expect(classDecl.primaryConstructorParams.map(\.name) == ["inner", "tag"].map(ctx.interner.intern))
        let allAreProperties = classDecl.primaryConstructorParams.allSatisfy { $0.isProperty }
        #expect(allAreProperties)
    }

    @Test(arguments: [
        "sealed", "operator", "infix", "tailrec", "suspend", "inline", "enum",
        "annotation", "companion", "const", "lateinit", "open", "override",
        "actual", "expect", "external", "vararg", "crossinline", "noinline",
    ])
    func testValueParameterNamedWithModifierKeywordIsNotDropped(_ keyword: String) throws {
        let source = """
        package demo
        fun makeIt(\(keyword): Int, tag: Int): Int = \(keyword) + tag
        """
        let (ast, ctx) = try buildAST(from: source)
        let funDecl = try #require(firstFunDecl(named: "makeIt", in: ast, interner: ctx.interner))

        #expect(funDecl.valueParams.map(\.name) == [keyword, "tag"].map(ctx.interner.intern))
    }

    @Test
    func testRealVarargModifierStillMarksParameterVararg() throws {
        let source = """
        package demo
        fun sum(vararg nums: Int): Int = 0
        """
        let (ast, ctx) = try buildAST(from: source)
        let funDecl = try #require(firstFunDecl(named: "sum", in: ast, interner: ctx.interner))
        let param = try #require(funDecl.valueParams.first)

        #expect(param.name == ctx.interner.intern("nums"))
        #expect(param.isVararg)
    }

    @Test
    func testConstructorPropertyNamedOverrideIsNotMisflaggedAsOverride() throws {
        let source = """
        package demo
        class Box(val override: Int)
        """
        let (ast, ctx) = try buildAST(from: source)
        let classDecl = try #require(firstClassDecl(named: "Box", in: ast, interner: ctx.interner))
        let param = try #require(classDecl.primaryConstructorParams.first)

        #expect(param.name == ctx.interner.intern(Keyword.override.rawValue))
        #expect(param.isProperty)
        #expect(!param.isOverrideProperty)
    }

    @Test
    func testRealOverrideModifierStillMarksConstructorPropertyOverride() throws {
        let source = """
        package demo
        interface Named { val name: String }
        class Person(override val name: String) : Named
        """
        let (ast, ctx) = try buildAST(from: source)
        let classDecl = try #require(firstClassDecl(named: "Person", in: ast, interner: ctx.interner))
        let param = try #require(classDecl.primaryConstructorParams.first)

        #expect(param.name == ctx.interner.intern("name"))
        #expect(param.isOverrideProperty)
    }

    @Test(arguments: ["this", "super", "object", "when", "class", "fun"])
    func testHardKeywordParameterNameIsRejected(_ keyword: String) throws {
        let source = """
        package demo
        class Box { fun f(\(keyword): Int) = 0 }
        """
        let (_, ctx) = try buildAST(from: source)
        #expect(ctx.diagnostics.hasError, "Expected '\(keyword)' as parameter name to be rejected")
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0002" })
    }

    @Test
    func testParameterNamedThisWithoutTypeIsRejected() throws {
        let source = """
        package demo
        class Box { fun f(this) { } }
        """
        let (_, ctx) = try buildAST(from: source)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0002" })
    }

    @Test(arguments: [
        "class Box(val this: Int)",
        "class Box(this: Int)",
        "class Box { constructor(this: Int) {} }",
        "class Box { fun f(vararg this: Int) = 0 }",
        "class Box { fun f(this vararg: Int) = 0 }",
        "class Box { fun f(@Suppress(\"x\") this: Int) = 0 }",
    ])
    func testThisParameterNameIsRejectedAcrossDeclarationShapes(_ declaration: String) throws {
        let source = """
        package demo
        \(declaration)
        """
        let (_, ctx) = try buildAST(from: source)
        #expect(ctx.diagnostics.hasError, "Expected 'this' parameter to be rejected in: \(declaration)")
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0002" })
    }

    @Test
    func testLocalAndAnonymousFunctionParameterNamedThisIsRejected() throws {
        let source = """
        package demo
        fun outer() {
            fun f(this: Int) = 0
            val g = fun(this: Int): Int { return 0 }
        }
        """
        let (_, ctx) = try buildAST(from: source)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0002" }.count == 2)
    }

    @Test
    func testBacktickedThisParameterNameIsAccepted() throws {
        let source = """
        package demo
        class Box { fun f(`this`: Int) = 0 }
        """
        let (ast, ctx) = try buildAST(from: source)
        let funDecl = try #require(firstFunDecl(named: "f", in: ast, interner: ctx.interner))
        #expect(!ctx.diagnostics.hasError, "Backticked `this` should stay valid: \(ctx.diagnostics.diagnostics)")
        #expect(funDecl.valueParams.map(\.name) == [ctx.interner.intern("this")])
    }

    @Test
    func testParameterSegmentWithoutANameIsRejected() throws {
        let source = """
        package demo
        class Box { fun f(123) = 0 }
        """
        let (_, ctx) = try buildAST(from: source)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0002" })
    }
}

@Suite
struct SoftKeywordLocalDeclarationNameTests {
    private func buildAST(from source: String) throws -> (ASTModule, CompilationContext) {
        let fakePath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [fakePath], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: fakePath, contents: Data(source.utf8))
        try runFrontend(ctx)
        return (try #require(ctx.ast), ctx)
    }

    /// Names of `Expr.localDecl` nodes in the module. `runFrontend` stops after
    /// `BuildASTPhase`, which is the phase that contains the defect, so the
    /// assertions below read the AST directly rather than waiting for a Sema
    /// diagnostic. `includeStdlib: false` keeps the arena to the test source,
    /// so an arena-wide scan cannot collide with a stdlib declaration.
    private func localDeclNames(_ ast: ASTModule) -> [InternedString] {
        ast.arena.exprs.compactMap { expr in
            guard case let .localDecl(name, _, _, _, _, _, _) = expr else { return nil }
            return name
        }
    }

    private func localFunDeclNames(_ ast: ASTModule) -> [InternedString] {
        ast.arena.exprs.compactMap { expr in
            guard case let .localFunDecl(name, _, _, _, _, _, _, _, _) = expr else { return nil }
            return name
        }
    }

    private func nameRefs(_ ast: ASTModule) -> [InternedString] {
        ast.arena.exprs.compactMap { expr in
            guard case let .nameRef(name, _) = expr else { return nil }
            return name
        }
    }

    @Test
    func declarationNameTokenAcceptsOutWhileTypePositionStillReservesIt() {
        #expect(TypeRefParserCore.isDeclarationNameToken(.softKeyword(.out)))
        #expect(!TypeRefParserCore.isTypeLikeNameToken(.softKeyword(.out)))
    }

    @Test
    func declarationNameTokenStillReservesIn() {
        #expect(!TypeRefParserCore.isDeclarationNameToken(.keyword(.in)))
        #expect(!TypeRefParserCore.isTypeLikeNameToken(.keyword(.in)))
    }

    @Test
    func localValNamedOutIsDeclared() throws {
        let (ast, ctx) = try buildAST(from: """
        fun f(): Int {
            val out = 1
            return out
        }
        """)
        #expect(
            localDeclNames(ast) == [ctx.interner.intern(SoftKeyword.out.rawValue)],
            "got \(localDeclNames(ast).map(ctx.interner.resolve))"
        )
        #expect(
            !nameRefs(ast).contains(ctx.interner.intern(Keyword.val.rawValue)),
            "the val keyword must not survive as a name reference; refs: \(nameRefs(ast).map(ctx.interner.resolve))"
        )
    }

    @Test
    func localVarNamedOutIsDeclaredAndAssignable() throws {
        let (ast, ctx) = try buildAST(from: """
        fun f(): Int {
            var out = 1
            out = out + 1
            return out
        }
        """)
        let decls = ast.arena.exprs.compactMap { expr -> (InternedString, Bool)? in
            guard case let .localDecl(name, isMutable, _, _, _, _, _) = expr else { return nil }
            return (name, isMutable)
        }
        #expect(decls.map(\.0) == [ctx.interner.intern(SoftKeyword.out.rawValue)], "got \(decls)")
        #expect(decls.first?.1 == true, "var must stay mutable")
        #expect(
            !nameRefs(ast).contains(ctx.interner.intern(Keyword.var.rawValue)),
            "the var keyword must not survive as a name reference; refs: \(nameRefs(ast).map(ctx.interner.resolve))"
        )
    }

    @Test
    func localFunctionNamedOutIsDeclared() throws {
        let (ast, ctx) = try buildAST(from: """
        fun f(): Int {
            fun out(): Int = 7
            return out()
        }
        """)
        #expect(
            localFunDeclNames(ast) == [ctx.interner.intern(SoftKeyword.out.rawValue)],
            "the local function must be named out, not its return type; got \(localFunDeclNames(ast).map(ctx.interner.resolve))"
        )
    }

    @Test
    func localExtensionNamedOutPreservesReceiver() throws {
        let (ast, ctx) = try buildAST(from: """
        fun f(): Int {
            fun Int.out(): Int = this
            return 7.out()
        }
        """)
        let receivers = ast.arena.exprs.compactMap { expr -> TypeRefID? in
            guard case let .localFunDecl(_, receiver, _, _, _, _, _, _, _) = expr else { return nil }
            return receiver
        }
        #expect(localFunDeclNames(ast) == [ctx.interner.intern(SoftKeyword.out.rawValue)])
        #expect(receivers.count == 1)
    }

    @Test
    func blockExpressionLocalNamedOutIsDeclared() throws {
        let (ast, ctx) = try buildAST(from: """
        fun f(flag: Boolean): Int {
            val result = if (flag) {
                val out = 2
                out
            } else {
                0
            }
            return result
        }
        """)
        let names = localDeclNames(ast)
        #expect(names.count == 2)
        #expect(Set(names) == Set(["out", "result"].map(ctx.interner.intern)), "got \(names.map(ctx.interner.resolve))")
        #expect(
            !nameRefs(ast).contains(ctx.interner.intern(Keyword.val.rawValue)),
            "refs: \(nameRefs(ast).map(ctx.interner.resolve))"
        )
    }

    @Test(arguments: ["out", "out,", "out: Int", "out: Int,"])
    func setterParameterNamedOutIsBound(parameter: String) throws {
        let (ast, ctx) = try buildAST(from: """
        class C {
            var x: Int = 0
                set(\(parameter)) { field = out + 1 }
        }
        """)
        let property = ast.arena.declarations().compactMap { decl -> PropertyDecl? in
            guard case let .propertyDecl(propertyDecl) = decl else { return nil }
            return propertyDecl
        }.first { $0.name == ctx.interner.intern("x") }
        let propertyDecl = try #require(property)
        let setter = try #require(propertyDecl.setter)
        let parameterName = try #require(setter.parameterName, "the setter lost its parameter name")
        #expect(parameterName == ctx.interner.intern(SoftKeyword.out.rawValue))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func objectLiteralSetterParameterNamedOutIsBound() throws {
        let (ast, ctx) = try buildAST(from: """
        interface Holder { var y: Int }

        fun make(): Holder = object : Holder {
            override var y: Int = 0
                set(out) { field = out + 2 }
        }
        """)
        let names = ast.arena.exprs.compactMap { expr -> InternedString? in
            guard case let .objectLiteral(_, declID, _) = expr,
                  let declID,
                  case let .objectDecl(objectDecl) = ast.arena.decl(declID)
            else {
                return nil
            }
            return objectDecl.memberProperties.compactMap { propertyID -> InternedString? in
                guard case let .propertyDecl(propertyDecl) = ast.arena.decl(propertyID) else { return nil }
                return propertyDecl.setter?.parameterName
            }.first
        }
        #expect(names == [ctx.interner.intern(SoftKeyword.out.rawValue)], "got \(names.map(ctx.interner.resolve))")
    }

    @Test
    func typeParameterVarianceStillParses() throws {
        let (ast, ctx) = try buildAST(from: """
        class Box<out T>(val v: T)
        """)
        let box = ast.arena.declarations().compactMap { decl -> ClassDecl? in
            guard case let .classDecl(classDecl) = decl else { return nil }
            return classDecl
        }.first { $0.name == ctx.interner.intern("Box") }
        let classDecl = try #require(box)
        let typeParam = try #require(classDecl.typeParams.first)
        #expect(
            typeParam.name == ctx.interner.intern("T"),
            "the type parameter name must be T, not the variance keyword"
        )
        #expect(typeParam.variance == .out, "variance must still be covariant")
    }
}

@Suite
struct EnumEntryFallbackTests {
    @Test(arguments: [
        ("enum class Target { enum }", ["enum"], [0]),
        ("enum class Target { companion }", ["companion"], [0]),
        ("enum class Target { enum, companion; fun read() = 5 }", ["enum", "companion"], [0, 0]),
        ("""
        fun combine(first: Int, second: Int) = first + second
        enum class Target(val code: Int) {
            enum(combine(1, 2)), companion(4);
            fun read() = code
        }
        """, ["enum", "companion"], [1, 1]),
        ("enum class Target { ; fun read() = 1 }", [], []),
        ("enum class Target { fun read() = 1 }", [], []),
    ])
    func collectsEntriesWithoutEnumEntrySyntaxNodes(
        source: String, expectedNames: [String], expectedArgumentCounts: [Int]
    ) throws {
        let parsed = parse(source)
        #expect(!parsed.arena.nodes.contains { $0.kind == .enumEntry })
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let target = try #require(firstClassDecl(named: "Target", in: ast, interner: context.interner))
        #expect(context.errorDiagnostics.isEmpty)
        #expect(target.enumEntries.map { context.interner.resolve($0.name) } == expectedNames)
        #expect(target.enumEntries.map { $0.constructorArgs.count } == expectedArgumentCounts)
    }
}
#endif
