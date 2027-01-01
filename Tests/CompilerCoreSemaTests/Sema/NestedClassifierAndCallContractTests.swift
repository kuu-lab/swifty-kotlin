@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite struct NestedClassifierLookupContractTests {
    @Test func sameShortNameNestedClassifiersRetainTheirQualifiedOwners() throws {
        let ctx = try semaContext(from: """
        class First { class Entry(val value: Int) }
        class Second { class Entry(val value: Int) }
        object Namespace { object Entry }
        object OtherNamespace { object Entry }
        fun construct(): First.Entry = First.Entry(1)
        fun singleton(): Namespace.Entry = Namespace.Entry
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expectedClass = try #require(ctx.symbol("First.Entry"))
        let expectedObject = try #require(ctx.symbol("Namespace.Entry"))
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ctx.interner.resolve(name) == "Entry"
        }
        #expect(calls.count == 2)
        for call in calls {
            if ast.arena.isExplicitCall(call) {
                let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(sema.symbols.symbol(selected)?.kind == .constructor)
                #expect(sema.symbols.parentSymbol(for: selected) == expectedClass)
            } else {
                #expect(sema.bindings.identifierSymbol(for: call) == expectedObject)
                #expect(sema.bindings.callBinding(for: call) == nil)
            }
        }
    }
}

@Suite
struct NestedConstructorNominalBoundTests {
    private let declarations = """
    interface Sink<T>
    class Buffer<T> : Sink<T> {
        constructor(initialCapacity: Int)
        constructor()
    }
    class Feed<T>(val element: T)
    fun observe(value: Any?) {}
    fun <T, C : Sink<in T>> Feed<T>.store(destination: C): C = destination
    """

    @Test(arguments: ["Buffer()", "Buffer(initialCapacity = 2)", "Buffer<Int>()"])
    func receiverBoundContextSelectsGenericConstructor(_ constructor: String) throws {
        let ctx = try semaContext(from: """
        \(declarations)
        fun example(feed: Feed<Int>) {
            observe(feed.store(\(constructor)))
            observe(feed.store<Int, Buffer<Int>>(\(constructor)))
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let buffer = ctx.interner.intern("Buffer")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee), name == buffer
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 2)
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.functionSignature(for: chosen)?.parameterTypes.count
                    == (constructor.contains("initialCapacity") ? 1 : 0))
            let type = try #require(sema.bindings.exprType(for: call))
            guard case let .classType(instance) = sema.types.kind(of: type) else {
                Issue.record("Expected the actual generic constructor's nominal result.")
                continue
            }
            #expect(instance.args == [.invariant(sema.types.intType)])
        }
    }
}

@Suite
struct NestedConstructorReferenceContractTests {
    @Test
    func selectsConstructorOwnerAcrossNestedAndInnerReceiverRoutes() throws {
        let ctx = try semaContext(from: """
        class Outer {
            class Nested(val n: Int)
            inner class Inner(val n: Int)
            fun implicit(): (Int) -> Inner = ::Inner
        }
        fun nested(): (Int) -> Outer.Nested = Outer::Nested
        fun bound(outer: Outer): (Int) -> Outer.Inner = outer::Inner
        fun unbound(): (Outer, Int) -> Outer.Inner = Outer::Inner
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let nested = try #require(ctx.symbol("Outer.Nested"))
        let inner = try #require(ctx.symbol("Outer.Inner"))
        var nestedCount = 0
        var boundInnerCount = 0
        var unboundInnerCount = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .callableRef(_, member, _) = expr else { continue }
            let reference = ExprID(rawValue: Int32(index))
            let constructor = try #require(sema.bindings.identifierSymbol(for: reference))
            #expect(sema.symbols.symbol(constructor)?.kind == .constructor)
            let owner = try #require(sema.symbols.parentSymbol(for: constructor))
            let type = try #require(sema.bindings.exprType(for: reference))
            guard case let .functionType(function) = sema.types.kind(of: type),
                  case let .classType(result) = sema.types.kind(of: function.returnType)
            else {
                Issue.record("Expected constructor function type and nominal result")
                continue
            }
            #expect(result.classSymbol == owner)
            if ctx.interner.resolve(member) == "Nested" {
                #expect(owner == nested)
                #expect(function.params == [sema.types.intType])
                nestedCount += 1
            } else {
                #expect(owner == inner)
                if sema.bindings.isUnboundCallableRef(reference) {
                    unboundInnerCount += 1
                } else {
                    #expect(function.params == [sema.types.intType])
                    boundInnerCount += 1
                }
            }
        }
        #expect(nestedCount == 1)
        #expect(boundInnerCount == 2)
        #expect(unboundInnerCount == 1)
    }
}

@Suite
struct NestedEnumCallApplicabilityTests {
    @Test(arguments: ["class", "object", "interface"])
    func enumClassifierCannotBeCalledAsBareValueOrConstructor(owner: String) throws {
        let ctx = makeContextFromSource("""
        \(owner) Outer { enum class E { A } }
        fun bad() = Outer.E()
        fun good(): Outer.E = Outer.E.A
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter { id in
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(id) else { return false }
            return ctx.interner.resolve(name) == "E" && ast.arena.isExplicitCall(id)
        }
        #expect(calls.count == 1)
        let bad = try #require(calls.first)
        #expect(sema.bindings.exprType(for: bad) == sema.types.errorType)
    }

    @Test(arguments: ["class", "object"])
    func realCompanionInvokeCanBeSelectedInsteadOfEnumConstructor(owner: String) throws {
        let ctx = try semaContext(from: """
        \(owner) Outer {
            enum class E {
                A;
                companion object {
                    operator fun invoke(): String = "zero"
                    operator fun invoke(n: Int): Int = n
                }
            }
        }
        fun zero(): String = Outer.E()
        fun one(): Int = Outer.E(1)
        fun entry(): Outer.E = Outer.E.A
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter {
            sema.bindings.isInvokeOperatorCall($0)
        }
        #expect(calls.count == 2)
        for call in calls {
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let parent = try #require(sema.symbols.parentSymbol(for: chosen))
            #expect(sema.symbols.symbol(parent)?.fqName.map(ctx.interner.resolve) == ["Outer", "E", "Companion"])
        }
    }
}

@Suite
struct NestedSingletonCallApplicabilityTests {
    @Test
    func bareNestedSingletonDoesNotImplyZeroArgumentInvoke() throws {
        let ctx = makeContextFromSource("""
        object Outer { object Nested }
        fun bad() = Outer.Nested()
        """, includeStdlib: false)
        try? runSema(ctx)
        #expect(ctx.diagnostics.hasError, "An object value is not a constructor call")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let id = try #require(ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.first { id in
            guard case let .memberCall(_, name, _, _, _) = ast.arena.expr(id) else { return false }
            return ctx.interner.resolve(name) == "Nested" && ast.arena.isExplicitCall(id)
        })
        #expect(sema.bindings.exprType(for: id) == sema.types.errorType)
    }

    @Test
    func explicitOperatorInvokeAndBareSingletonAccessRemainAvailable() throws {
        let ctx = try semaContext(from: """
        object Outer { object Nested { operator fun invoke(): String = "nested" } }
        fun call(): String = Outer.Nested()
        fun value(): Outer.Nested = Outer.Nested
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let called = try #require(ctx.symbol("Outer.Nested.invoke"))
        let ids = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }
        #expect(ids.contains { sema.bindings.callBinding(for: $0)?.chosenCallee == called
            && sema.bindings.isInvokeOperatorCall($0) })
    }
}

@Suite
struct PrivateNestedWildcardImportTests {
    @Test
    func nestedClassifierStarImportIsAvailableInsideItsPrivateOwner() throws {
        let source = """
        package sample
        import sample.A.B.*

        class A {
            private class B { class D }
            fun make(): String {
                D()
                return "OK"
            }
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fileID = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath()))
        let scope = try #require(TypeCheckScopeBuilder().buildFileScopes(
            ast: ast,
            sema: sema,
            interner: ctx.interner,
            sourceManager: ctx.sourceManager
        )[fileID.rawValue])
        let nestedType = try #require(ctx.symbol("sample.A.B.D"))
        #expect(scope.lookup(ctx.interner.intern("D")).contains(nestedType))
    }

    @Test
    func nestedClassifierStarImportStillRejectsUseOutsideItsPrivateOwner() throws {
        let declaration = """
        package sample

        class A {
            private class B { class D }
            fun make(): String = D().toString()
        }
        """
        let usage = """
        package client
        import sample.A.B.*

        class Outside { fun outside(): Any = D() }
        """
        try withTemporaryFiles(contents: [declaration, usage]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            do { try runSema(ctx) } catch {}
            let sema = try #require(ctx.sema)
            let privateOwner = try #require(ctx.symbol("sample.A.B"))
            let nestedType = try #require(ctx.symbol("sample.A.B.D"))
            #expect(sema.symbols.parentSymbol(for: nestedType) == privateOwner)
            let outside = try #require(ctx.symbol("client.Outside"))
            #expect(sema.symbols.parentSymbol(for: outside) == nil)
            let fileID = try #require(ctx.sourceManager.fileID(forPath: paths[1]))
            let ast = try #require(ctx.ast)
            let scope = try #require(TypeCheckScopeBuilder().buildFileScopes(
                ast: ast,
                sema: sema,
                interner: ctx.interner,
                sourceManager: ctx.sourceManager
            )[fileID.rawValue])
            #expect(scope.lookup(ctx.interner.intern("D")).contains(nestedType))
            #expect(!VisibilityChecker(symbols: sema.symbols, sourceManager: ctx.sourceManager, interner: ctx.interner)
                .isAccessible(try #require(sema.symbols.symbol(nestedType)), fromFile: fileID, enclosingClass: nil))
            let errors = ctx.errorDiagnostics
            #expect(!errors.isEmpty, "Expected the inaccessible nested type use to be rejected")
            #expect(errors.allSatisfy { ["KSWIFTK-SEMA-0040", "KSWIFTK-SEMA-0023"].contains($0.code) }, "Unexpected diagnostics: \(errors)")
        }
    }

    @Test
    func qualifiedNestedTypeControlNeedsNoImport() throws {
        let source = """
        package sample

        class A {
            private class B { class D }
            fun make(): String {
                B.D()
                return "OK"
            }
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func explicitNestedClassifierImportIsCheckedAtItsUseSite() throws {
        let source = """
        package sample
        import sample.Obj.CInObj.Tt

        private object Obj {
            private class CInObj { class Tt }
            fun make(): Any {
                Tt()
                return "OK"
            }
        }

        fun box(): Any = Obj.make()
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
