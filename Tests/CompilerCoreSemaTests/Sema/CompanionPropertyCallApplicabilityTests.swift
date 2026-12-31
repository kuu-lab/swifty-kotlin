@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CompanionPropertyCallApplicabilityTests {
    @Test
    func nonCallableCompanionPropertyCannotBeInvoked() throws {
        let ctx = makeContextFromSource("""
        class C { companion object { val value: Int = 1 } }
        fun bad() = C.value()
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func callablePropertyAndOrdinarySameNameFunctionsUseInvocation() throws {
        let ctx = try semaContext(from: """
        class C { companion object { val f: () -> String = { "valid" } } }
        class D { companion object { val f: () -> Int = { 7 }; fun f(): String = "function" } }
        class E { companion object { val f: Int = 7 } }
        fun E.Companion.f(): String = "extension"
        fun callable(): String = C.f()
        fun direct(): String = D.f()
        fun extensionCall(): String = E.f()
        fun bare(): () -> Int = D.f
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ids = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr($0) else { return false }
            return ctx.interner.resolve(name) == "f" && ast.arena.isExplicitCall($0)
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
        #expect(ids.count == 3)
        let callable = try #require(ids.first)
        #expect(sema.bindings.callableValueCalls[callable] != nil)
        let direct = try #require(ids.dropFirst().first)
        let function = try #require(sema.bindings.callBinding(for: direct)?.chosenCallee)
        #expect(sema.symbols.symbol(function)?.fqName.map(ctx.interner.resolve) == ["D", "Companion", "f"])
        for id in ids {
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
        }
        let bareIDs = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr($0) else { return false }
            return ctx.interner.resolve(name) == "f" && !ast.arena.isExplicitCall($0)
        }
        #expect(bareIDs.count == 1)
        let bare = try #require(bareIDs.first)
        let property = try #require(sema.bindings.identifierSymbol(for: bare))
        let propertySymbol = try #require(sema.symbols.symbol(property))
        #expect(propertySymbol.kind == .property)
        #expect(propertySymbol.fqName.map(ctx.interner.resolve) == ["D", "Companion", "f"])
        let propertyType = try #require(sema.bindings.exprType(for: bare))
        guard case let .functionType(callback) = sema.types.kind(of: propertyType) else {
            Issue.record("Expected companion callable property type")
            return
        }
        #expect(callback.params.isEmpty)
        #expect(callback.returnType == sema.types.intType)
        #expect(sema.bindings.callableValueCalls[bare] == nil)
    }
    @Test
    func callableCompanionPropertyWithArgumentsUsesOrdinaryInvocation() throws {
        let ctx = try semaContext(from: """
        class C { companion object { val f: (Int) -> String = { "valid" } } }
        class D { companion object { val f: (Int) -> Int = { it }; fun f(x: Int): String = "function" } }
        class E { companion object { val f: Int = 7 } }
        fun E.Companion.f(x: Int): String = "extension"
        fun callable(): String = C.f(1)
        fun direct(): String = D.f(2)
        fun extensionCall(): String = E.f(3)
        fun bare(): (Int) -> Int = D.f
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let ids = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr($0) else { return false }
            return ctx.interner.resolve(name) == "f" && ast.arena.isExplicitCall($0)
        }.sorted { ast.arena.exprRange($0)!.start.offset < ast.arena.exprRange($1)!.start.offset }
        #expect(ids.count == 3)
        let callable = try #require(ids.first)
        #expect(sema.bindings.callableValueCalls[callable] != nil)
        let direct = try #require(ids.dropFirst().first)
        #expect(sema.bindings.callBinding(for: direct)?.chosenCallee != nil)
        for id in ids { #expect(sema.bindings.exprType(for: id) == sema.types.stringType) }
    }

    @Test(arguments: ["C.f(\"wrong\")", "C.f(1, 2)", "C.f(wrong = 1)"])
    func inapplicableCompanionCallableArgumentsAreRejected(call: String) throws {
        let ctx = makeContextFromSource("""
        class C { companion object { val f: (Int) -> String = { "valid" } } }
        fun bad() = \(call)
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct EnumEntryInvocationApplicabilityTests {
    @Test
    func explicitEnumEntryCallRequiresOperatorInvoke() throws {
        let ctx = makeContextFromSource("""
        enum class E { A }
        fun bad() = E.A()
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let id = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first {
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr($0) else { return false }
            return ctx.interner.resolve(name) == "A" && ast.arena.isExplicitCall($0)
        })
        #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
    }

    @Test
    func actualEnumEntryOperatorInvokeAndBareEntryRemainValid() throws {
        let ctx = try semaContext(from: """
        enum class E { A; operator fun invoke(): String = "invoke" }
        fun call(): String = E.A()
        fun bare(): E = E.A
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let chosen = try #require(ctx.symbol("E.invoke"))
        #expect(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.contains {
            sema.bindings.isInvokeOperatorCall($0) && sema.bindings.callBinding(for: $0)?.chosenCallee == chosen
        })
    }
}
