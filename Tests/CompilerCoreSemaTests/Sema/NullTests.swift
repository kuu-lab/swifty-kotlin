#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct NullAssertionExpectedTypeTests {
    private func check(_ source: String) throws {
        let ctx = try semaContext(from: [source], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map(\.message))")
    }

    @Test
    func infersOperandFromExpectedType() throws {
        try check("""
            fun <T> nullable(): T? = null
            val value: String = nullable()!!
            """)
    }

    @Test
    func infersGenericReturnThroughNullAssertion() throws {
        let source = """
            @Suppress("UNCHECKED_CAST")
            fun <T> f() = 1L as T
            fun main() {
                val x: Int = f()!!
            }
            """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let callExpr = try call(named: "f", path: ctx.inputPath(), in: ctx)
        let binding = try #require(sema.bindings.callBinding(for: callExpr))
        #expect(binding.substitutedTypeArguments == [sema.types.makeNullable(sema.types.intType)])
    }

    @Test
    func infersExtensionDelegateConstructorFromReceiver() throws {
        try check("""
            class UserDataProperty<in R>(val key: String) {
                operator fun getValue(thisRef: R, desc: Any): String = key
                operator fun setValue(thisRef: R, desc: Any, value: String) {}
            }
            var String.calc: String by UserDataProperty("K")
            """)
    }

    @Test
    func infersExtensionFactoryWithAndWithoutNullAssertion() throws {
        try check("""
            class Ref<T>(val value: T)
            class Delegate<T>(val value: T)
            operator fun <T> Ref<T>.provideDelegate(host: Any?, prop: Any): Delegate<T> = Delegate(value)
            operator fun <T> Delegate<T>.getValue(host: Any?, prop: Any): T = value
            fun <T> List<Ref<*>>.getElement(index: Int): Ref<T> = this[index] as Ref<T>
            fun test(list: List<Ref<*>>) {
                val first: String by list.getElement(0)!!
                val second: String by list.getElement(0)
            }
            """)
    }

    @Test
    func infersImplicitReceiverExtensionFactory() throws {
        try check("""
            class TypeInference { val value: String by providerFun() }
            class Inv<T>(val x: T)
            fun <T, R> T.providerFun() = object : DelegateProvider<T, R>() {
                override fun provideDelegate(thisRef: T, property: Any): Inv<R> = Inv("OK") as Inv<R>
            }
            operator fun <T> Inv<T>.getValue(thisRef: Any?, property: Any): T = x
            abstract class DelegateProvider<T, R> {
                abstract operator fun provideDelegate(thisRef: T, property: Any): Inv<R>
            }
            """)
    }

    @Test
    func infersProviderFromMutablePropertySetter() throws {
        try check("""
            class Delegate<T>(val data: T)
            operator fun Delegate<*>.getValue(host: Any?, prop: Any): String = "OK"
            operator fun <T> Delegate<T>.setValue(host: Any?, prop: Any, value: T) {}
            operator fun <T> String.provideDelegate(host: Any?, prop: Any): Delegate<T> = Delegate(this as T)
            var value: String by "OK"
            var explicit: String by "OK".provideDelegate(null, "")
            """)
    }

    @Test
    func infersNestedConstructorFromInheritedDelegate() throws {
        try check("""
            class OptionDescriptor<T>
            interface ArgumentValueDelegate<T> {
                operator fun getValue(host: Any?, prop: Any): T
            }
            abstract class CLIEntity<T>(val delegate: ArgumentValueDelegate<T>) {
                operator fun provideDelegate(host: Any?, prop: Any): ArgumentValueDelegate<T> = delegate
            }
            abstract class AbstractOption<T : Any, R>(delegate: ArgumentValueDelegate<R>) : CLIEntity<R>(delegate)
            class NullableValue<T : Any>(descriptor: OptionDescriptor<T>) : ArgumentValueDelegate<T?> {
                override fun getValue(host: Any?, prop: Any): T? = null
            }
            class NullableOption<T : Any>(descriptor: OptionDescriptor<T>) : AbstractOption<T, T?>(NullableValue(descriptor))
            fun test() {
                val value: List<Any>? by NullableOption(OptionDescriptor())
            }
            """)
    }

    @Test
    func rejectsIncompatibleFactoryArgument() throws {
        let source = """
            class Delegate<T>(val value: T) {
                operator fun getValue(host: Any?, prop: Any): T = value
            }
            fun <T> delegate(value: T): Delegate<T> = Delegate(value)
            val property: String by delegate(1)
            """
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains { $0.severity == .error })
        }
    }

    @Test
    func dispatchesAbstractProvideDelegateVirtually() throws {
        let source = """
            class Owner { val value: String by provider() }
            class Inv<T>(val value: T)
            fun <T, R> T.provider(): Provider<T, R> = object : Provider<T, R>() {
                override fun provideDelegate(host: T, prop: Any): Inv<R> = Inv("OK") as Inv<R>
            }
            operator fun <T> Inv<T>.getValue(host: Any?, prop: Any): T = value
            abstract class Provider<T, R> {
                abstract operator fun provideDelegate(host: T, prop: Any): Inv<R>
            }
            """
        let ctx = try kirContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "Owner", in: module, interner: ctx.interner)
        let name = ctx.interner.intern("provideDelegate")
        #expect(body.contains { instruction in
            guard case let .virtualCall(_, callee, _, _, _, _, _, .vtable(_)) = instruction else {
                return false
            }
            return callee == name
        })
    }

    @Test
    func dispatchesAbstractProviderForTopLevelAndLocalProperties() throws {
        let source = """
            class Delegate { operator fun getValue(host: Any?, prop: Any): String = "OK" }
            abstract class Provider {
                abstract operator fun provideDelegate(host: Any?, prop: Any): Delegate
            }
            fun provider(): Provider = object : Provider() {
                override fun provideDelegate(host: Any?, prop: Any): Delegate = Delegate()
            }
            val top: String by provider()
            fun local(): String {
                val value: String by provider()
                return value
            }
            fun main() {}
            """
        let ctx = try kirContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let module = try #require(ctx.kir)
        let name = ctx.interner.intern("provideDelegate")
        for functionName in ["main", "local"] {
            let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
            #expect(body.contains { instruction in
                guard case let .virtualCall(_, callee, _, _, _, _, _, .vtable(_)) = instruction else {
                    return false
                }
                return callee == name
            }, "Expected virtual provideDelegate in \(functionName)")
        }
    }

    private func call(named name: String, path: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
        #expect(calls.count == 1)
        return try #require(calls.first)
    }
}

@Suite
struct NullComparisonSmartCastTests {
    private func makeContextWithoutStdlib(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test func nullSmartCastOriginal() throws {
        let ctx = try semaContext(from: """
        fun String?.foo() = this ?: "OK"
        fun foo(i: Int?): String {
            if (i == null) return i.foo()
            return "$i"
        }
        fun box() = foo(null)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func nullSmartCastMinimal() throws {
        let ctx = try semaContext(from: """
        fun String?.foo() = this ?: "OK"
        fun resolveFromNullInt(x: Int?): String {
            if (x == null) return x.foo()
            return "not-null"
        }
        fun box(): String = resolveFromNullInt(null)
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func nullSmartCastWhenSubject() throws {
        let ctx = try semaContext(from: """
        fun String?.foo() = this ?: "OK"
        fun resolveFromNullWhen(x: Int?): String {
            return when (x) {
                null -> x.foo()
                else -> "not-null"
            }
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func nullSmartCastControls() throws {
        let ctx = try semaContext(from: """
        fun String?.foo() = this ?: "OK"
        fun fromString(x: String?): String {
            if (x == null) return x.foo()
            return "not-null"
        }
        fun fromNothing(x: Nothing?): String {
            if (x == null) return x.foo()
            return "not-null"
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func safeCallEqualityWithNonNullValueNarrowsReceiver() throws {
        let ctx = makeContextWithoutStdlib("""
        class N(var color: Int)
        fun test(u: N?) {
            if (u?.color == 1) {
                u.color = 0
                val read = u.color
            }
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func safeCallNullComparisonNarrowsOnlyTheNonNullResultBranch() throws {
        let ctx = makeContextWithoutStdlib("""
        class N(var color: Int)
        fun test(u: N?) {
            if (u?.color != null) {
                u.color = 0
            }
            if (u?.color == null) {
                u.color = 1
            }
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0026").count == 1)
    }

    @Test func safeCallEqualityDoesNotNarrowForNullableOrUnequalComparands() throws {
        let ctx = makeContextWithoutStdlib("""
        class N(val color: Int)
        fun test(u: N?, expected: Int?) {
            if (u?.color == expected) {
                u.color
            }
            if (u?.color != 1) {
                u.color
            }
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0026").count == 2)
    }

    @Test func notNullBranchDoesNotSmartCastToNothing() throws {
        let ctx = makeContextWithoutStdlib("""
        fun String?.foo() = this ?: "OK"
        fun fromInt(x: Int?): String {
            if (x != null) {
                return x.foo()
            }
            return "null"
        }
        class C {
            fun known(): Int = 1
            private fun secret(): Int = 2
        }
        fun unsafe(x: C?) { if (x == null) { x.known() } }
        fun missing(x: C?) { if (x == null) { x.absent() } }
        fun inaccessible(x: C?) { if (x == null) { x.secret() } }
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.map(\.code).sorted() == [
            "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0024",
            "KSWIFTK-SEMA-0026", "KSWIFTK-SEMA-0040",
        ])
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("'absent'") })
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0040" && $0.message.contains("'secret'") })
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for name in ["foo", "known", "absent", "secret"] {
            let calls = memberCallExprIDs(
                named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
            )
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
        }
    }

    @Test func unstableVarDoesNotSmartCastInNullBranch() throws {
        let ctx = try semaContext(from: """
        fun String?.foo() = this ?: "OK"
        fun test() {
            var x: Int? = 1
            val mutate = { x = 2 }
            if (x == null) {
                x.foo()
            }
            mutate()
        }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
        #expect(ctx.diagnostics.diagnostics.contains(where: { $0.code == "KSWIFTK-SEMA-0024" }))
    }
}

@Suite
struct NullBranchMutableMapTypeArgumentTests {
    @Test
    func attributesMapOfKeepsMutableMapTypeArgumentsAfterNullInitialization() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        fun attributesMapOf(vararg pairs: String?): Map<String, String> {
            var result: MutableMap<String, String>? = null
            for (i in 0..pairs.size - 1 step 2) {
                val k = pairs[i]
                val v = pairs[i + 1]
                if (k != null && v != null) {
                    if (result == null) result = linkedMapOf()
                    val typedResult: MutableMap<String, String> = result
                    val size: Int = result.size
                    result.put(k, v)
                }
            }
            return result ?: emptyMap()
        }

        fun minimalReproduction() {
            var result: MutableMap<String, String>? = null
            if (result == null) result = linkedMapOf()
            result.put("key", "value")
        }

        fun nonNullInitializer() {
            var result: MutableMap<String, String> = linkedMapOf()
            result.put("key", "value")
        }

        fun nullableGuard(result: MutableMap<String, String>?) {
            if (result == null) return
            result.put("key", "value")
        }

        fun explicitNotNullAssertion() {
            var result: MutableMap<String, String>? = null
            if (result == null) result = linkedMapOf()
            result!!.put("key", "value")
        }

        class Box<T> { fun set(value: T) {} }
        fun genericBoxControl() {
            var box: Box<String>? = null
            if (box == null) box = Box()
            box.set("value")
        }
        """
        let ctx = try semaContext(from: source, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let putCall = try #require(firstExprID(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ctx.interner.resolve(name) == "put"
        })
        guard case let .memberCall(receiver, _, _, _, _) = ast.arena.expr(putCall) else {
            Issue.record("Expected MutableMap.put member call")
            return
        }
        let receiverType = try #require(sema.bindings.exprType(for: receiver))
        #expect(
            sema.types.displayName(of: receiverType, symbols: sema.symbols, interner: ctx.interner)
                == "MutableMap<String, String>",
            "Receiver type was \(sema.types.displayName(of: receiverType, symbols: sema.symbols, interner: ctx.interner))"
        )
    }
}
#endif
