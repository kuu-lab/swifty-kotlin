@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct InheritedInterfaceDefaultArgumentTests {
    private func makeContext(_ source: String, cache: Bool = false) -> CompilationContext {
        let path = "/tmp/inherited-interface-default.kt"
        let ctx = makeCompilationContext(inputs: [path], frontendFlags: cache ? ["sema-cache"] : [], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
    private let declarations = """
    interface Api { fun label(value: String = "ok"): String }
    open class Impl { fun label(value: String): String = value }
    class Leaf : Impl(), Api
    """

    @Test
    func inheritedImplementationKeepsReceiverScopedDefaultOwner() throws {
        let ctx = makeContext(declarations + "\nfun sample(): String = Leaf().label()")
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let implementation = try #require(sema.symbols.lookupAll(fqName: ["Impl", "label"].map(ctx.interner.intern)).first)
        let owner = try #require(sema.symbols.lookupAll(fqName: ["Api", "label"].map(ctx.interner.intern)).first)
        let binding = try #require(sema.bindings.callBindings.values.first { $0.chosenCallee == implementation })
        #expect(binding.defaultArgumentOwner == owner)
        #expect(sema.symbols.functionSignature(for: implementation)?.valueParameterHasDefaultValues == [false])
        #expect(sema.symbols.overrideDefaultsBaseSymbol(for: implementation) == nil)
    }

    @Test(arguments: [
        "fun sample(): String = Impl().label()",
        "fun sample(): String { val base: Impl = Leaf(); return base.label() }",
        "class Other : Impl(); fun sample(): String = Other().label()",
    ])
    func defaultsDoNotLeakOutsideTheInterfaceReceiver(source: String) throws {
        let ctx = makeContext(declarations + "\nfun warm(): String = Leaf().label()\n" + source)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-0480" })
    }

    @Test(arguments: [
        "fun sample(): String { val api: Api = Leaf(); return api.label() }",
        "fun sample(): String = Leaf().label(value = \"explicit\")",
        "class Explicit : Api { override fun label(value: String) = value }; fun sample(): String = Explicit().label()",
        "interface Chain : Api; class Chained : Impl(), Chain; fun sample(): String = Chained().label()",
        "open class Generic<T> { fun label(value: T): T = value }; class Specialized : Generic<String>(), Api; fun sample(): String = Specialized().label()",
        "interface Left : Api; interface Right : Api; class Diamond : Impl(), Left, Right; fun sample(): String = Diamond().label()",
        "interface GenericMethod { fun <T> f(x: T, n: Int = 1): T }; open class MethodImpl { fun <U> f(x: U, n: Int): U = x }; class MethodLeaf : MethodImpl(), GenericMethod; fun sample(): String = MethodLeaf().f(\"ok\")",
    ])
    func existingAndTransitiveDefaultsRemainApplicable(source: String) throws {
        let ctx = makeContext(declarations + "\n" + source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func shorterOverloadWinsOverInheritedDefault() throws {
        let ctx = makeContext("""
        interface Api { fun f(x: Int = 1): Int }
        open class Impl { fun f(): Int = 0; fun f(x: Int): Int = x }
        class Leaf : Impl(), Api
        fun sample(): Int = Leaf().f()
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let overloads = sema.symbols.lookupAll(fqName: ["Impl", "f"].map(ctx.interner.intern))
        let chosen = try #require(sema.bindings.callBindings.values.first { overloads.contains($0.chosenCallee) })
        #expect(sema.symbols.functionSignature(for: chosen.chosenCallee)?.parameterTypes.isEmpty == true)
    }

    @Test
    func ambiguousDefaultOwnersRemainRejected() throws {
        let ctx = makeContext(declarations + """

        interface OtherApi { fun label(value: String = "other"): String }
        class Ambiguous : Impl(), Api, OtherApi
        fun sample(): String = Ambiguous().label()
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0480"])
    }

    @Test
    func differentSignaturesKeepDefaultsOnTheInterface() throws {
        let ctx = makeContext(declarations + """

        interface Different { fun label(value: Int = 1): String }
        abstract class Mismatch : Impl(), Different
        fun sample(x: Mismatch): String = x.label()
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let implementation = try #require(sema.symbols.lookupAll(fqName: ["Impl", "label"].map(ctx.interner.intern)).first)
        let interfaceMember = try #require(sema.symbols.lookupAll(fqName: ["Different", "label"].map(ctx.interner.intern)).first)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == interfaceMember })
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == implementation })
        #expect(sema.symbols.functionSignature(for: implementation)?.valueParameterHasDefaultValues == [false])
    }

    @Test(arguments: [false, true])
    func superCallsCannotUseReceiverScopedDefaults(warmFirst: Bool) throws {
        let declarations = """
        interface Api { fun label(value: String = "ok"): String }
        open class Impl { fun label(value: String): String = value }
        open class Leaf : Impl(), Api
        """
        let warm = "fun warm(): String = Leaf().label()\n"
        let child = "class Child : Leaf() { fun sample(): String = super.label() }\n"
        let ctx = makeContext(declarations + "\n" + (warmFirst ? warm + child : child + warm))
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: [false, true], [false, true])
    func superCallsCannotOmitAnInheritedVarargDefault(warmFirst: Bool, cache: Bool) throws {
        let declarations = """
        interface Api { fun count(vararg values: String = arrayOf("api")): Int }
        open class Impl { fun count(vararg values: String): Int = 0 }
        open class Leaf : Impl(), Api
        """
        let warm = "fun warm(): Int = Leaf().count()\n"
        let child = "class Child : Leaf() { fun sample(): Int = super.count() }\n"
        let ctx = makeContext(declarations + "\n" + (warmFirst ? warm + child : child + warm), cache: cache)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0306" })
    }

    @Test
    func callableReferencesKeepReceiverScopedDefaultOwner() throws {
        let ctx = makeContext("""
        interface Api<T> { fun number(input: T, suffix: String = "!"): String }
        open class IntBase { fun number(input: Int, suffix: String): String = suffix }
        class IntLeaf: IntBase(), Api<Int>
        fun sample() {
            val bound: (Int) -> String = IntLeaf()::number
            val unbound: (IntLeaf, Int) -> String = IntLeaf::number
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let implementation = try #require(sema.symbols.lookupAll(fqName: ["IntBase", "number"].map(ctx.interner.intern)).first)
        let owner = try #require(sema.symbols.lookupAll(fqName: ["Api", "number"].map(ctx.interner.intern)).first)
        let bindings = sema.bindings.callableReferenceBindings.values.filter { $0.chosenCallee == implementation }
        #expect(bindings.count == 2)
        #expect(bindings.allSatisfy { $0.defaultArgumentOwner == owner && $0.isCallableReferenceAdapter })
        #expect(sema.symbols.functionSignature(for: implementation)?.valueParameterHasDefaultValues == [false, false])
        #expect(sema.symbols.overrideDefaultsBaseSymbol(for: implementation) == nil)
    }

    @Test(arguments: [
        "fun sample() { val bad: () -> String = Impl()::label }",
        "fun sample() { val bad: (Impl) -> String = Impl::label }",
        "class Other : Impl(); fun sample() { val bad: () -> String = Other()::label }",
    ])
    func callableReferenceDefaultsDoNotLeakToOtherReceivers(source: String) throws {
        let ctx = makeContext(declarations + "\nfun warm() { val valid: () -> String = Leaf()::label }\n" + source)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        // Callable-reference specialization against the expected shape reports
        // its own constraint failure, not the initializer path.
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-TYPE-0001" })
    }
}

/// Regression coverage for KUU-4013: a nominal owner whose written supertype
/// clause contains several unresolvable names used to blow up
/// `unqualifiedFallbackNominals`'s inherited-nested-classifier probe. Every
/// unresolved clause name re-entered `declaredSupertypeInstanceTypes` for the
/// same owner, which resolved the clause again and multiplied the work by the
/// clause arity at every recursion level — the reaktive `FlatMapObserver`
/// shape (builder-lambda observer with `in` type parameters and an inner
/// class) hung `collectAllHeaders` for 25s+ on a single file.
///
/// The fix has three parts, all exercised below: the parent-ID set is only
/// computed when a same-named candidate can actually use it, a still-open
/// owner closure contributes nothing to a cyclic re-entry, and completed
/// closures are memoized keyed on context + symbol-table size.
@Suite
struct HeaderSupertypeClosureRegressionTests {
    private func context(_ source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: false,
            stdlibLibraryPath: nil, allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    /// Three unresolved supertypes made the old code descend ~3^levels into
    /// the same closure enumeration; this input needed minutes before the
    /// fix and milliseconds after. The loose bound only distinguishes
    /// "completed" from "exploded" so a loaded runner cannot flake it.
    @Test
    func unresolvedSupertypeClauseDoesNotRecurseExponentially() throws {
        let ctx = try context("""
        package repro

        private class Obs<T>(
            private val mapper: (T) -> Unit
        ) : MissingBase(), MissingObserver<T>(), MissingCallback {
            fun f(cb: Callbacks<T>) {}
            fun g(cb: Callbacks<T>) {}
        }
        """)
        let start = Date()
        try runSema(ctx)
        let elapsed = Date().timeIntervalSince(start)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" },
            "expected unresolved-type diagnostics, got \(ctx.diagnostics.diagnostics)"
        )
        #expect(elapsed < 30, "header collection exploded again: \(elapsed)s")
    }

    /// Same shape, but every "missing" name exists as a nested classifier of
    /// an unrelated class: the candidate scan does find non-package parents,
    /// so the owner-closure computation really is demanded — the in-progress
    /// cycle guard is what terminates the descent here.
    @Test
    func sameNamedClassifierCycleDoesNotRecurseExponentially() throws {
        let ctx = try context("""
        package repro

        class Outer {
            class MissingBase
            class MissingObserver
            class MissingCallback
            class Callbacks
        }

        private class Obs<T>(
            private val mapper: (T) -> Unit
        ) : MissingBase(), MissingObserver<T>(), MissingCallback {
            fun f(cb: Callbacks<T>) {}
            fun g(cb: Callbacks<T>) {}
            fun h(cb: Callbacks<T>) {}
        }
        """)
        let start = Date()
        try runSema(ctx)
        let elapsed = Date().timeIntervalSince(start)
        #expect(
            ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" },
            "expected unresolved-type diagnostics, got \(ctx.diagnostics.diagnostics)"
        )
        #expect(elapsed < 30, "inherited-nested-classifier probe exploded again: \(elapsed)s")
    }

    /// The memoized closures must still serve the legitimate KUU-3636/3637
    /// recovery: a bare nested classifier name inside a subtype resolves
    /// through the superclass chain across several member signatures.
    @Test
    func inheritedNestedClassifierStillResolvesAcrossMembers() throws {
        let ctx = try context("""
        open class Base { class Entry { fun get(): String = "x" } }
        class Child : Base() {
            fun first(): Entry? = null
            fun second(): Entry? = null
            fun third(): Entry? = null
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct MarkerSmartCastConstructorTests {
    // KUU-2138: retain List<T> when the first flow fact is a marker check.
    @Test func originalReproducerInfersTheOuterTypeParameter() throws {
        let ctx = try semaContext(
            from: """
        interface Marker
        class View<T>(val values: List<T>)
        fun <T> wrap(values: List<T>): View<T> =
            if (values is Marker) View(values) else View(values)
        fun main() {}
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let wrap = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("wrap")]).first)
        let signature = try #require(sema.symbols.functionSignature(for: wrap))
        let calls = ast.arena.exprs.indices.map { ExprID(rawValue: Int32($0)) }.filter { id in
            guard case let .call(callee, _, _, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return name == ctx.interner.intern("View")
        }
        #expect(calls.count == 2)
        for call in calls {
            #expect(sema.bindings.exprType(for: call) == signature.returnType)
            guard case let .call(_, _, arguments, _) = ast.arena.expr(call) else { continue }
            let argument = try #require(arguments.first)
            let argumentType = try #require(sema.bindings.exprType(for: argument.expr))
            #expect(sema.types.isSubtype(argumentType, signature.parameterTypes[0]))
        }
    }

    @Test(arguments: [
        "if (values is Marker) View(values) else View(values)",
        "if (values is Marker) View<T>(values) else View<T>(values)",
        "if (values is Marker?) View(values) else View(values)",
        "if (values is Marker?) { acceptMarker(values); View(values) } else View(values)",
        "if (values !is Marker) View(values) else View(values)",
        "if (values is Marker) { acceptMarker(values); acceptList(values); View(values) } else View(values)",
        "if (values is Marker) { val view = View(values); view } else View(values)",
        "if (values is Marker && values is Other) { acceptMarker(values); acceptOther(values); View(values) } else View(values)",
        "if (values is Marker && values is Other) { val view = View(values); view } else View(values)"
    ])
    func preservesGenericListContract(body: String) throws {
        let ctx = try semaContext(
            from: """
        interface Marker
        interface Other
        class View<T>(val values: List<T>)
        fun acceptMarker(values: Marker) {}
        fun acceptOther(values: Other) {}
        fun <T> acceptList(values: List<T>) {}
        fun <T> wrap(values: List<T>): View<T> = \(body)
        fun concrete(values: List<Int>): View<Int> =
            if (values is Marker) View(values) else View(values)
        fun nullable(values: List<Int>?): View<Int>? =
            if (values is Marker) View(values) else null
        fun nullableElements(values: List<Int?>): View<Int?> =
            if (values is Marker) View(values) else View(values)
        fun <T : Any> bounded(values: T) {
            if (values is Marker?) acceptMarker(values)
        }
        fun main() {}
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun <T> bad(values: Any): View<T>? = if (values is Marker) View<T>(values) else null",
        "fun bad(values: List<String>): View<Int>? = if (values is Marker) View<Int>(values) else null",
        "fun bad(values: List<Int?>): View<Int>? = if (values is Marker) View<Int>(values) else null",
        "fun bad(values: List<Int>): Marker = if (values is Marker) values else values",
        "fun bad(values: List<Int>): Marker { if (values is Marker) return values; return values }",
        "fun bad(values: List<Int>?): View<Int>? = if (values is Marker?) View(values) else null",
        "fun <T> bad(values: T) { if (values is Marker?) acceptMarker(values) }",
        "fun <T : Any?> bad(values: T) { if (values is Marker?) acceptMarker(values) }",
        "fun <T : Any> bad(values: T?) { if (values is Marker?) acceptMarker(values) }"
    ])
    func rejectsMissingContracts(declaration: String) throws {
        let ctx = try semaContext(
            from: """
        interface Marker
        class View<T>(val values: List<T>)
        fun acceptMarker(values: Marker) {}
        \(declaration)
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains {
            // Argument-position rejections are SEMA-0473, return-position
            // rejections are SEMA-0469; older shapes keep the generic codes.
            ["KSWIFTK-TYPE-0001", "KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0473", "KSWIFTK-SEMA-0469"].contains($0.code)
        })
    }
}

@Suite
struct InitBlockReturnTests {
    private func context(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test func rejectsReturnInInitBlock() throws {
        let ctx = context("""
        class C { init { return } }
        """)

        try runSema(ctx)

        assertHasDiagnostic("KSWIFTK-SEMA-0312", in: ctx)
    }

    @Test func initBlockReturnCannotTargetEnclosingFunction() throws {
        let ctx = context("""
        fun outer() {
            class Local { init { return } }
        }
        """)

        try runSema(ctx)

        assertHasDiagnostic("KSWIFTK-SEMA-0312", in: ctx)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.functionReturnLambdaPaths.isEmpty)
    }

    @Test func nestedLocalFunctionCanReturnFromItsOwnBody() throws {
        let ctx = context("""
        class C {
            init {
                fun helper() { return }
            }
        }
        """)

        try runSema(ctx)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test func initBlockCanReturnToNestedLambdaLabel() throws {
        let ctx = context("""
        inline fun run2(block: () -> Unit) = block()

        class C { init { run2 { return@run2 } } }
        """)

        try runSema(ctx)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct InitBlockFunctionPropertyInvocationTests {
    @Test(arguments: [
        "v = it",
        "value -> v = value",
    ])
    func functionPropertyCallInfersLambdaParameterInInitBlock(_ lambdaBody: String) throws {
        let ctx = try semaContext(
            from: """
        class P<T>(private val ex: ((T) -> Unit) -> Unit) {
            var v: Any? = null
            init { ex { \(lambdaBody) } }
        }
        """,
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0022" })
    }
}
