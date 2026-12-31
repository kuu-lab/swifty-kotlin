#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

// KUU-4094: an annotation written *before* the `context(...)` clause degraded
// the whole declaration into a statement, so `@OptIn(...)` never reached the
// function symbol — and usages inside `contract { }` reported
// KSWIFTK-SEMA-OPT-IN even though the annotation covered them (arrow-core's
// `@OptIn(ExperimentalContracts::class) context(raise: Raise<E>) inline fun`).
@Suite
struct ContextClauseOptInTests {
    private static let raisePrelude = """
    import kotlin.contracts.ExperimentalContracts
    import kotlin.contracts.InvocationKind
    import kotlin.contracts.contract

    interface Raise<in E> { fun raise(e: @UnsafeVariance E): Nothing }
    """

    @Test
    func optInBeforeContextCoversContractBlock() throws {
        let ctx = runSemaCollectingDiagnostics("""
        \(Self.raisePrelude)
        @OptIn(ExperimentalContracts::class)
        context(raise: Raise<E>)
        inline fun <E> withError2(t: () -> E): E {
            contract { callsInPlace(t, InvocationKind.EXACTLY_ONCE) }
            return t()
        }
        """)
        #expect(diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx).isEmpty,
                "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains(where: isError),
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func markerBeforeContextCoversContractBlock() throws {
        let ctx = runSemaCollectingDiagnostics("""
        \(Self.raisePrelude)
        @ExperimentalContracts
        context(raise: Raise<E>)
        inline fun <E> marked(t: () -> E): E {
            contract { callsInPlace(t, InvocationKind.EXACTLY_ONCE) }
            return t()
        }
        """)
        #expect(diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx).isEmpty,
                "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains(where: isError),
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func optInAfterContextCoversContractBlock() throws {
        let ctx = runSemaCollectingDiagnostics("""
        \(Self.raisePrelude)
        context(raise: Raise<E>)
        @OptIn(ExperimentalContracts::class)
        inline fun <E> contextFirst(t: () -> E): E {
            contract { callsInPlace(t, InvocationKind.EXACTLY_ONCE) }
            return t()
        }
        """)
        #expect(diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx).isEmpty,
                "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains(where: isError),
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func classLevelOptInCoversMemberContextContract() throws {
        let ctx = runSemaCollectingDiagnostics("""
        \(Self.raisePrelude)
        @OptIn(ExperimentalContracts::class)
        class Holder<E> {
            context(raise: Raise<E>)
            fun member(t: () -> E): E {
                contract { callsInPlace(t, InvocationKind.EXACTLY_ONCE) }
                return t()
            }
        }
        """)
        #expect(diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx).isEmpty,
                "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains(where: isError),
                "\(ctx.diagnostics.diagnostics)")
    }

    // KUU-3980: the literal arrow-core report — function-level @OptIn with a
    // named context parameter must cover the contract{} body. Regression
    // coverage for the parser fix that keeps annotations before `context(...)`
    // on the FunDecl (see optInBeforeContextCoversContractBlock above); this
    // pins the exact reported shape: star import, non-generic context type,
    // inferred Unit return.
    @Test
    func kuu3980FunctionOptInCoversContractUnderContextParam() throws {
        let ctx = runSemaCollectingDiagnostics("""
        import kotlin.contracts.*

        interface R

        @OptIn(ExperimentalContracts::class)
        context(r: R)
        inline fun f(block: () -> Unit) {
            contract { callsInPlace(block, InvocationKind.EXACTLY_ONCE) }
            block()
        }
        """)
        #expect(diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx).isEmpty,
                "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains(where: isError),
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func contractUsageInsideContextFunctionStillRequiresOptIn() throws {
        let ctx = runSemaCollectingDiagnostics("""
        \(Self.raisePrelude)
        context(raise: Raise<E>)
        fun <E> bare(t: () -> E) {
            contract { callsInPlace(t, InvocationKind.EXACTLY_ONCE) }
            t()
        }
        """)
        let optIns = diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx)
        #expect(optIns.count == 2, "\(ctx.diagnostics.diagnostics)")
        #expect(optIns.allSatisfy(isError))
    }

    @Test
    func annotationBeforeContextStaysOnTheFunDecl() throws {
        let ctx = runSemaCollectingDiagnostics("""
        interface Raise<in E>
        @OptIn(ExperimentalContracts::class)
        context(raise: Raise<E>) fun sameLine() {}
        """)
        let ast = try #require(ctx.ast)
        let funDecls = ast.files.flatMap(\.topLevelDecls).compactMap { id -> FunDecl? in
            guard case let .funDecl(funDecl) = ast.arena.decl(id) else { return nil }
            return funDecl
        }
        let sameLine = try #require(funDecls.first { ctx.interner.resolve($0.name) == "sameLine" })
        #expect(sameLine.annotations.map(\.name).contains("OptIn"))
        #expect(sameLine.contextReceivers.count == 1)
    }

    private func runSemaCollectingDiagnostics(_ source: String) -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        do {
            try runSema(ctx)
        } catch {
            // Each test asserts the expected diagnostics.
        }
        return ctx
    }

    private func diagnostics(withCode code: String, in ctx: CompilationContext) -> [Diagnostic] {
        ctx.diagnostics.diagnostics.filter { $0.code == code }
    }

    private func isError(_ diagnostic: Diagnostic) -> Bool {
        diagnostic.severity == .error
    }
}

@Suite
struct ContextualImplicitInvokeResolutionTests {
    private func context(_ source: String) -> CompilationContext {
        makeContextFromSource(
            source,
            frontendFlags: ["opt-in=kotlin.ExperimentalContextParameters"],
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
    }

    private func selectedInvoke(
        _ ctx: CompilationContext
    ) throws -> (SemaModule, ExprID, SymbolID) {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let invokeCall = try #require(ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard sema.bindings.isInvokeOperatorCall(id) else {
                return nil
            }
            return id
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: invokeCall))
        return (sema, invokeCall, binding.chosenCallee)
    }

    @Test func memberInvokeUsesAvailableContextParameter() throws {
        let ctx = context("""
        fun <T, R> with(receiver: T, block: T.() -> R): R = block(receiver)

        class Bar {
            context(a: Int)
            operator fun invoke() {}
        }

        context(a: String)
        operator fun Bar.invoke() {}

        fun use(foo: Bar) { with(1) { foo() } }

        class C(val value: Int)
        fun enclosing() {
            val obj = object {
                context(scope: C)
                fun objectMember(count: Int, text: String): Int = count
            }
        }
        """)

        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let (sema, call, chosen) = try selectedInvoke(ctx)
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.bindings.isInvokeOperatorCall(call))
        #expect(signature.contextParameterTypes == [sema.types.intType])
        #expect(binding.contextParameterReceiverSymbols.count == 1)
        #expect(binding.contextParameterReceiverSymbols.first.flatMap { $0 } != nil)
        #expect(sema.symbols.parentSymbol(for: chosen).flatMap(sema.symbols.symbol)?.name == ctx.interner.intern("Bar"))

        do {
            let memberName = ctx.interner.intern("objectMember")
            let member = try #require(sema.bindings.declSymbols.values.first {
                sema.symbols.symbol($0)?.name == memberName
            })
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.parameterTypes == [sema.types.intType, sema.types.stringType])
            #expect(signature.contextParameterTypes.count == 1)
            #expect(signature.contextParameterTypes == signature.contextReceiverTypes)
            #expect(signature.valueParameterSymbols.count == 2)
            #expect(signature.contextParameterSymbols.count == 1)
            let expectedParameters = [
                (signature.valueParameterSymbols.first, "count"),
                (signature.valueParameterSymbols.last, "text"),
                (signature.contextParameterSymbols.first, "scope"),
            ]
            for (optionalSymbol, name) in expectedParameters {
                let symbol = try #require(optionalSymbol)
                #expect(sema.symbols.parentSymbol(for: symbol) == member)
                #expect(sema.symbols.symbol(symbol)?.name == ctx.interner.intern(name))
            }
        }
    }

    @Test func extensionInvokeUsesAvailableContextParameter() throws {
        let ctx = context("""
        fun <T, R> with(receiver: T, block: T.() -> R): R = block(receiver)

        class Bar

        context(a: Int)
        operator fun Bar.invoke() {}

        val foo: Bar = Bar()
        fun use() { with(1) { foo() } }
        """)

        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let (sema, call, chosen) = try selectedInvoke(ctx)
        let signature = try #require(sema.symbols.functionSignature(for: chosen))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.bindings.isInvokeOperatorCall(call))
        #expect(signature.contextParameterTypes == [sema.types.intType])
        #expect(binding.contextParameterReceiverSymbols.count == 1)
        #expect(binding.contextParameterReceiverSymbols.first.flatMap { $0 } != nil)
        #expect(signature.receiverType != nil)
    }

    /// KUU-3897: `g()` on a `context(String, Int) () -> String` value must bind
    /// a receiver symbol for *every* context slot — the outer `with` String
    /// receiver for slot 0 and the inner `with` Int receiver for slot 1 — or
    /// lowering drops the unresolvable argument and calls the runtime invoke
    /// bridge with a mismatched arity.
    @Test func callableValueInvokeBindsEveryContextReceiverSlot() throws {
        let ctx = context("""
        fun <T, R> with(receiver: T, block: T.() -> R): R = block(receiver)

        context(a: String, n: Int) fun tag(): String = "$a$n"

        fun main() {
            val g: context(String, Int) () -> String = ::tag
            with("x") { with(7) { g() } }
        }
        """)

        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let binding = try #require(ast.arena.exprs.indices.compactMap { index -> CallableValueCallBinding? in
            sema.bindings.callableValueCallBinding(for: ExprID(rawValue: Int32(index)))
        }.first { binding in
            guard case let .functionType(functionType) = sema.types.kind(
                of: sema.types.makeNonNullable(binding.functionType)
            ) else { return false }
            return functionType.contextReceivers.count == 2
        })
        #expect(binding.contextReceiverSymbols.count == 2)
        #expect(binding.contextReceiverSymbols.allSatisfy { $0 != nil })
        // Each slot resolves to a *different* tower entry: the outer `with`
        // String receiver for slot 0 and the inner `with` Int receiver for
        // slot 1.
        #expect(binding.contextReceiverSymbols[0] != binding.contextReceiverSymbols[1])
    }

    @Test func invokeWithoutRequiredContextKeepsContextDiagnostic() throws {
        let ctx = context("""
        class Bar {
            context(a: Int)
            operator fun invoke() {}
        }

        fun use(bar: Bar) { bar() }
        """)

        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-CTX-002"
                && $0.message.contains("Int")
        }, "Expected a missing Int context diagnostic: \(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0002"
        }, "Context failure should not degrade to overload failure: \(ctx.diagnostics.diagnostics)")
    }

    @Test func localFunctionScopesAndContextualInvokeResolveIndependently() throws {
        let ctx = context("""
        fun <T, R> with(receiver: T, block: T.() -> R): R = block(receiver)

        class Bar {
            context(a: Int)
            operator fun invoke(): String = "context(Int) Bar.invoke "
        }

        context(a: String)
        operator fun Bar.invoke(): String = "context(String) Bar.invoke "

        class Foo {
            val foo = Bar()

            fun test(): String {
                fun foo(): String = "local foo "
                return with("") { foo() } + with(1) { foo() }
            }

            fun test2(): String {
                fun String.foo(): String = "local foo "
                return with("") { foo() } + with(1) { foo() }
            }

            fun test3(): String {
                context(a: String) fun foo(): String = "local foo "
                return with("") { foo() } + with(1) { foo() }
            }

            fun test4(): String = with("") { foo() }
        }
        """)

        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let invokeCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            return sema.bindings.isInvokeOperatorCall(id) ? id : nil
        }
        #expect(invokeCalls.count == 3)
        let invokeContextTypes = invokeCalls.compactMap { call in
            sema.bindings.callBinding(for: call)
                .flatMap { sema.symbols.functionSignature(for: $0.chosenCallee) }
        }.flatMap(\.contextParameterTypes)
        #expect(invokeContextTypes.filter { $0 == sema.types.intType }.count == 2)
        #expect(invokeContextTypes.filter { $0 == sema.types.stringType }.count == 1)
        let invokeBindings = invokeCalls.compactMap { sema.bindings.callBinding(for: $0) }
        #expect(invokeBindings.count == 3)
        #expect(invokeBindings.allSatisfy {
            $0.contextParameterReceiverSymbols.count == 1
                && $0.contextParameterReceiverSymbols.first.flatMap { $0 } != nil
        })
    }
}

@Suite
struct ContextParameterDefaultArgumentTests {
    @Test
    func namedContextParameterIsInDefaultValueScope() throws {
        let ctx = try semaContext(
            from: """
        open class C(val value: Int)

        context(ctx: C)
        fun topLevel(value: C = ctx) = value.value

        fun enclosing() {
            context(ctx: C, count: Int)
            fun <T : C> local(value: C = ctx, sample: T) = value.value + sample.value + count
            val transformer: (Int, String) -> String = fun(index, text): String {
                val copied: Int = index
                return text
            }
        }
        """,
            frontendFlags: ["opt-in=kotlin.ExperimentalContextParameters"],
            includeStdlib: false
        )

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let localName = ctx.interner.intern("local")
        let local = try #require(ast.arena.exprs.indices.compactMap { index -> SymbolID? in
            guard case let .localFunDecl(name, _, _, _, _, _, _, _, _) = ast.arena.exprs[index],
                  name == localName else { return nil }
            return sema.bindings.identifierSymbol(for: ExprID(rawValue: Int32(index)))
        }.first)
        let signature = try #require(sema.symbols.functionSignature(for: local))
        let c = try #require(ctx.symbol("C"))
        let cType = sema.types.make(.classType(ClassType(classSymbol: c)))
        #expect(signature.contextReceiverTypes == [cType, sema.types.intType])
        #expect(signature.contextParameterTypes == [cType, sema.types.intType])
        #expect(signature.contextParameterSymbols.compactMap {
            sema.symbols.symbol($0).map { ctx.interner.resolve($0.name) }
        } == ["ctx", "count"])
        #expect(signature.typeParameterUpperBoundsList == [[cType]])

    }
}

#endif
