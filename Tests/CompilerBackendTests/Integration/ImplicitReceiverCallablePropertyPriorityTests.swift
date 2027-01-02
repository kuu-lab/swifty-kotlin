@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitReceiverCallablePropertyPriorityTests {
    private static let provider = """
        package providers
        class Holder(val action: (Int) -> Int) {
            fun member(): Int = action(2)
        }
        class NoArgs(val action: () -> Int)
        class Strings(val action: (String) -> Int)
        class Bytes(val action: (Byte) -> Int)
        class Optional(val action: ((Int) -> Int)?)
        class Mixed(val pair: (Int, String) -> Int)
        class Member(val action: (Int) -> Int) {
            fun action(x: Int): Long = 3L
        }
        open class Parent(val action: (Int) -> Int)
        class Child(action: (Int) -> Int): Parent(action)
        fun action(x: Int): String = "scope"
        fun pair(x: Int, y: Int): String = "pair"
        fun <T, R> inside(x: T, block: T.() -> R): R = x.block()
        """

    private static let valid = """
        package client
        import providers.*
        fun Holder.extension(): Int = action(2)
        fun explicit(h: Holder): Int = h.action(2)
        fun Holder.explicitThis(): Int = this.action(2)
        fun localMember(h: Holder): Int = h.member()
        fun Holder.nearer(): Long {
            fun action(x: Int): Long = 1L
            return action(2)
        }
        fun NoArgs.zero(): String = action(2)
        fun Strings.wrongInput(): String = action(2)
        fun Bytes.narrow(): Int = action(2)
        fun Bytes.tooLarge(): String = action(256)
        fun Optional.nullable(): String = action(2)
        fun Mixed.wrongSecond(): String = pair(2, 3)
        fun Member.realMember(): Long = action(2)
        fun Child.inherited(): Int = action(2)
        fun Holder.localValue(): Long {
            val action: (Int) -> Long = { 4L }
            return action(2)
        }
        fun Holder.argument(value: Int): Int = action(value)
        fun scoped(h: Holder): Int = inside(h) { action(2) }
        """

    private static let invalid = """
        package client
        import providers.*
        fun Holder.wrong(): String = action(2)
        fun Holder.wrongValue(x: Int): String = action(x)
        fun NoArgs.wrongZero(): Int = action(2)
        fun Strings.wrongArg(): Int = action(2)
        """

    @Test
    func sourceMemberPropertyPrecedesApplicableScopeFunction() throws {
        try checkClients { client, expected in
            try semaContext(from: [Self.provider, client], expecting: expected)
        }
    }

    @Test
    func importedMemberPropertyPrecedesApplicableScopeFunction() throws {
        try withCompiledLibrary(
            source: Self.provider, moduleName: "ImplicitCallProvider",
            includeStdlib: false, allowDefaultStdlibLibrary: false
        ) { library in
            try checkClients { client, expected in
                try withTemporaryFile(contents: client) { path in
                    let context = makeCompilationContext(
                        inputs: [path], searchPaths: [library],
                        includeStdlib: false, allowDefaultStdlibLibrary: false
                    )
                    try runSema(context)
                    assertExpectedDiagnostics(expected, in: context)
                    return context
                }
            }
        }
    }

    private func checkClients(
        compile: (String, [ExpectedDiagnostic]) throws -> CompilationContext
    ) throws {
        let samePackage = try compile("""
            package providers
            fun Holder.inPackage(): Int = action(2)
            fun Strings.inapplicable(): String = action(2)
            """, [])
        try checkProperty("inPackage", owner: "Holder", in: samePackage)
        try checkScopeFunction("inapplicable", in: samePackage)

        let valid = try compile(Self.valid, [])
        try checkProperty("extension", owner: "Holder", in: valid)
        try checkProperty("argument", owner: "Holder", in: valid)
        try checkProperty("narrow", owner: "Bytes", in: valid)
        try checkProperty("inherited", owner: "Parent", in: valid)
        for name in ["zero", "wrongInput", "tooLarge", "nullable"] {
            try checkScopeFunction(name, in: valid)
        }
        try checkScopeFunction("wrongSecond", symbol: "providers.pair", in: valid)
        let sema = try #require(valid.sema)
        let member = try call("realMember", in: valid)
        let chosen = try #require(sema.bindings.callBinding(for: member)?.chosenCallee)
        #expect(sema.symbols.symbol(chosen)?.kind == .function)
        #expect(sema.symbols.parentSymbol(for: chosen) == valid.symbol("providers.Member"))
        #expect(sema.bindings.exprType(for: member) == sema.types.longType)

        let invalid = try compile(Self.invalid, [
            .error("KSWIFTK-SEMA-0469", count: 4),
            .error("KSWIFTK-TYPE-0001", count: 2),
        ])
        try checkProperty("wrong", owner: "Holder", in: invalid)
        try checkProperty("wrongValue", owner: "Holder", in: invalid)
        try checkScopeFunction("wrongZero", in: invalid)
        try checkScopeFunction("wrongArg", in: invalid)
    }

    private func call(_ name: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        return try #require(ast.sortedFiles.flatMap(\.topLevelDecls).compactMap { decl -> ExprID? in
            guard case let .funDecl(function) = ast.arena.decl(decl),
                  ctx.interner.resolve(function.name) == name,
                  case let .expr(expr, _) = function.body else { return nil }
            return expr
        }.first)
    }

    private func checkProperty(_ name: String, owner: String, in ctx: CompilationContext) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let property = try #require(ctx.symbol("providers.\(owner).action"))
        let expression = try call(name, in: ctx)
        guard case let .call(callee, _, _, _) = ast.arena.expr(expression) else {
            Issue.record("Expected a call in \(name)")
            return
        }
        #expect(sema.bindings.identifierSymbol(for: callee) == property)
        #expect(sema.bindings.implicitReceiverMemberReceiverType(for: callee) != nil)
        #expect(sema.bindings.callableValueCallBinding(for: expression)?.target == .localValue(property))
        #expect(sema.bindings.callBinding(for: expression) == nil)
        #expect(sema.bindings.exprType(for: expression) == sema.types.intType)
    }

    private func checkScopeFunction(
        _ name: String, symbol: String = "providers.action", in ctx: CompilationContext
    ) throws {
        let sema = try #require(ctx.sema)
        let function = try #require(ctx.symbol(symbol))
        let expression = try call(name, in: ctx)
        #expect(sema.bindings.callBinding(for: expression)?.chosenCallee == function)
        #expect(sema.bindings.callableValueCallBinding(for: expression) == nil)
        #expect(sema.bindings.exprType(for: expression) == sema.types.stringType)
    }
}
