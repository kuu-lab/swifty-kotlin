#if canImport(Testing)
@testable import CompilerCore
import Testing
import Foundation
import TestStdlibCache
@testable import CompilerTestSupport

/// KUU-3796: a constructor's class type parameters share symbols with the
/// class's lexical type parameters. Inside the class body, `P(key)` with
/// `key: T` must infer `P<T>` from the expected type — not `P<Any?>` from the
/// parameter's declared `Any?`.
@Suite
struct ClassTypeParameterConstructorInferenceTests {
    @Test
    func classTypeVariableArgumentToAnyParameterUsesExpectedType() throws {
        let ctx = makeContextFromSource("""
        class P<T>(val a: Any?) {
            fun f(key: T): P<T> {
                return P(key)
            }
        }
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "P", in: ast, interner: ctx.interner))
        let type = try #require(sema.bindings.exprType(for: call))
        guard case let .classType(classType) = sema.types.kind(of: type) else {
            Issue.record("Expected P class type")
            return
        }
        let ownerParameter = sema.types.allTypeParameterSymbols(for: classType.classSymbol).first
        guard case let .invariant(argument) = classType.args.first,
              case let .typeParam(parameter) = sema.types.kind(of: argument),
              parameter.symbol == ownerParameter
        else {
            Issue.record("Expected P<T>, got \(sema.types.renderType(type))")
            return
        }
    }

    @Test func multiParameterConstructorBindsAllClassParametersFromExpected() throws {
        let ctx = makeContextFromSource("""
        class PersistentOrderedMap<K, V>(
            val firstKey: Any?,
            val lastKey: Any?,
            val payload: V
        ) {
            fun put(key: K, value: V): PersistentOrderedMap<K, V> {
                return PersistentOrderedMap(key, key, value)
            }
        }
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func boundedClassTypeVariableArgumentToAnyParameterUsesExpectedType() throws {
        let ctx = makeContextFromSource("""
        class Q<T : Any>(val a: Any?) {
            fun f(key: T): Q<T> {
                return Q(key)
            }
        }
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func expressionBodyUsesDeclaredReturnTypeAsExpectedType() throws {
        // KUU-4577: the expression-body form must propagate the declared
        // return type `P<T>` as the expected type of `P(key)`, exactly like
        // the block-body `return P(key)` form.
        let ctx = makeContextFromSource("""
        class P<T>(val a: Any?) {
            fun f(key: T): P<T> = P(key)
        }
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "P", in: ast, interner: ctx.interner))
        let type = try #require(sema.bindings.exprType(for: call))
        guard case let .classType(classType) = sema.types.kind(of: type) else {
            Issue.record("Expected P class type")
            return
        }
        let ownerParameter = sema.types.allTypeParameterSymbols(for: classType.classSymbol).first
        guard case let .invariant(argument) = classType.args.first,
              case let .typeParam(parameter) = sema.types.kind(of: argument),
              parameter.symbol == ownerParameter
        else {
            Issue.record("Expected P<T>, got \(sema.types.renderType(type))")
            return
        }
    }

    @Test func covariantConstructorParameterStillInfersFromExpected() throws {
        let ctx = try makeArtifactTestContext("""
        class CBox<out T>(val a: Any?) {
            fun f(key: @UnsafeVariance T): CBox<T> = CBox(key)
        }
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func declaredLocalTypeExpectationBindsConstructorParameters() throws {
        let ctx = makeContextFromSource("""
        class DBox<T>(val a: Any?) {
            fun f(key: T): DBox<T> {
                val d: DBox<T> = DBox(key)
                return d
            }
        }
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func unrelatedExpectedTypeLeavesConstructorParameterUnbound() throws {
        // Kotlin cannot infer T when the expected type does not mention the
        // constructor's class, so the call must still be rejected.
        let ctx = makeContextFromSource("""
        interface Holder
        class P<T>(val a: Any?) : Holder
        fun make(): Holder = P(1)
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(!errors.isEmpty, "P(1) without a usable expected type must not infer P<Any?>")
    }

    @Test func explicitConstructorTypeArgumentStillWins() throws {
        let ctx = makeContextFromSource("""
        class P<T>(val a: Any?) {
            fun f(key: T): P<T> = P<T>(key)
        }
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    /// The covariant case depends on the real imported UnsafeVariance annotation.
    /// The other focused cases only use declarations in their own user source.
    private func makeArtifactTestContext(_ source: String) throws -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let library = try #require(CompilerOptions.defaultStdlibLibraryPath, "Shared stdlib artifact must be available")
        let manifest = URL(fileURLWithPath: library).appendingPathComponent("manifest.json")
        try #require(FileManager.default.fileExists(atPath: manifest.path), "Shared stdlib artifact must have a manifest")
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}

/// KUU-3839 / KT-78073: a `fun interface` SAM constructor used directly as a
/// property delegate (`by ReadOnlyProperty { ... }`) binds its type arguments
/// from the delegate convention — the getValue `thisRef` argument supplies
/// in-position parameters and the lambda's return type supplies the rest.
@Suite
struct FunInterfaceDelegateInferenceTests {

    @Test
    func testSamConstructorDelegateInfersInterfaceArguments() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        package kuu3839

        import kotlin.reflect.KProperty

        fun interface ReadOnlyProperty<in T, out V> {
            operator fun getValue(thisRef: T, property: KProperty<*>): V
        }

        val topLevel by ReadOnlyProperty { _, property -> property }

        fun box(): String {
            val property1 by ReadOnlyProperty { _, property -> property }
            return property1.name
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .executable,
                includeStdlib: true,
                allowDefaultStdlibLibrary: true
            )
            try runSema(ctx)
            let diagnostics = diagnosticsForPath(paths[0], in: ctx)
            #expect(
                diagnostics.filter { $0.severity == .error }.isEmpty,
                "SAM-converted delegate must resolve getValue and the KProperty member: \(diagnostics.map { "\($0.code): \($0.message)" }.joined(separator: " | "))"
            )
        }
    }

    @Test
    func testSamConstructorDelegateBindsMemberThisRef() throws {
        TestStdlibCache.shared.prepare()
        let source = """
        package kuu3839member

        import kotlin.reflect.KProperty

        fun interface ReadOnlyProperty<in T, out V> {
            operator fun getValue(thisRef: T, property: KProperty<*>): V
        }

        class Holder {
            fun marker(): String = "member"
            val member by ReadOnlyProperty { thisRef, property -> thisRef.marker() }
        }
        """
        try withTemporaryFiles(contents: [source]) { paths in
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .executable,
                includeStdlib: true,
                allowDefaultStdlibLibrary: true
            )
            try runSema(ctx)
            let diagnostics = diagnosticsForPath(paths[0], in: ctx)
            #expect(
                diagnostics.filter { $0.severity == .error }.isEmpty,
                "Member delegates bind the getValue thisRef type parameter to the class: \(diagnostics.map { "\($0.code): \($0.message)" }.joined(separator: " | "))"
            )
        }
    }
}

/// KUU-3862: a statically `Iterable<T>`-typed receiver resolves the
/// `maxOf`/`minOf`/`maxOfOrNull`/`minOfOrNull` selector overloads through
/// the collection member fallback, which picked the first registered
/// candidate. `Iterable.maxOfOrNull` registers the `(T) -> Double`
/// overload before the generic `(T) -> R` one, so `xs.maxOfOrNull { it }`
/// bound the Double overload and Int selector results were unboxed as
/// Double bits (`3.0E-323`). The selector's inferred return type must
/// drive the choice: the non-generic `(T) -> Double` / `(T) -> Float`
/// overloads only when the selector returns that type, and the generic
/// `(T) -> R` overload for every other selector result.
@Suite
struct IterableExtremaSelectorBindingTests {
    /// What the bound overload's selector parameter must return.
    private enum SelectorReturn {
        /// The generic `(T) -> R` overload — the selector's return type is
        /// the callee's own type parameter.
        case generic
        case double
        case float
    }

    private static func expectSelectorReturn(
        _ want: SelectorReturn,
        callID: ExprID,
        calleeName: String,
        sema: SemaModule
    ) throws {
        let binding = try #require(
            sema.bindings.callBinding(for: callID),
            "\(calleeName): call must have a bound callee"
        )
        #expect(
            sema.symbols.isSourceBackedSymbol(binding.chosenCallee),
            "\(calleeName): must bind a bundled-source overload"
        )
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let lastParam = try #require(signature.parameterTypes.last)
        guard case let .functionType(fnType) = sema.types.kind(
            of: sema.types.makeNonNullable(lastParam)
        ) else {
            Issue.record("\(calleeName): selector parameter is not a function type")
            return
        }
        let selectorReturn = sema.types.makeNonNullable(fnType.returnType)
        switch want {
        case .generic:
            guard case .typeParam = sema.types.kind(of: selectorReturn) else {
                Issue.record(
                    "\(calleeName): expected the generic (T) -> R overload, got selector return \(sema.types.renderType(selectorReturn))"
                )
                return
            }
        case .double:
            #expect(
                selectorReturn == sema.types.doubleType,
                "\(calleeName): expected the (T) -> Double overload, got selector return \(sema.types.renderType(selectorReturn))"
            )
        case .float:
            #expect(
                selectorReturn == sema.types.floatType,
                "\(calleeName): expected the (T) -> Float overload, got selector return \(sema.types.renderType(selectorReturn))"
            )
        }
    }

    @Test
    func iterableMaxOfOrNullBindsOverloadBySelectorReturnType() throws {
        let source = """
        fun main() {
            val xs: Iterable<Int> = listOf(4, 5, 6)
            println(xs.maxOfOrNull { it })
            println(xs.maxOfOrNull { it.toDouble() })
            println(xs.maxOfOrNull { it.toFloat() })
            println(xs.maxOfOrNull { "x" })
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected Iterable maxOfOrNull calls to resolve, got \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "maxOfOrNull", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 4, "Expected four user maxOfOrNull calls, got \(calls)")

        let expected: [SelectorReturn] = [.generic, .double, .float, .generic]
        for (callID, want) in zip(calls, expected) {
            try Self.expectSelectorReturn(want, callID: callID, calleeName: "maxOfOrNull", sema: sema)
        }
    }

    @Test
    func iterableExtremaFamilyBindsOverloadBySelectorReturnType() throws {
        let source = """
        fun main() {
            val xs: Iterable<Int> = listOf(4, 5, 6)
            println(xs.minOfOrNull { it })
            println(xs.minOfOrNull { it.toDouble() })
            println(xs.maxOf { it })
            println(xs.maxOf { it.toDouble() })
            println(xs.minOf { it })
            println(xs.minOf { it.toFloat() })
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "Expected Iterable extrema calls to resolve, got \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expectations: [(String, SelectorReturn)] = [
            ("minOfOrNull", .generic), ("minOfOrNull", .double),
            ("maxOf", .generic), ("maxOf", .double),
            ("minOf", .generic), ("minOf", .float),
        ]
        for (memberName, want) in expectations {
            // Match calls by source order: each member is called twice, the
            // plain `{ it }` selector first.
            let calls = memberCallExprIDs(named: memberName, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let callID = want == .generic ? calls.first : calls.dropFirst().first
            let resolvedCallID = try #require(
                callID,
                "\(memberName): expected a user call for selector \(want)"
            )
            try Self.expectSelectorReturn(want, callID: resolvedCallID, calleeName: memberName, sema: sema)
        }
    }

    @Test
    func iterableMaxOfOrNullResultTypeFollowsSelectorReturnType() throws {
        let source = """
        fun pick(xs: Iterable<Int>): Int? = xs.maxOfOrNull { it }
        fun pickD(xs: Iterable<Int>): Double? = xs.maxOfOrNull { it.toDouble() }
        fun pickS(xs: Iterable<Int>): String? = xs.maxOfOrNull { "x" }
        fun main() {
            val xs: Iterable<Int> = listOf(4, 5, 6)
            val i: Int? = xs.maxOfOrNull { it }
            val d: Double? = xs.maxOfOrNull { it.toDouble() }
            val f: Float? = xs.maxOfOrNull { it.toFloat() }
            println("$i $d $f")
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "selector-typed results must satisfy Int?/Double?/Float?/String? bindings; got \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "maxOfOrNull", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 6, "Expected six user maxOfOrNull calls, got \(calls)")

        let expectedReturnTypes: [TypeID] = [
            sema.types.makeNullable(sema.types.intType),
            sema.types.makeNullable(sema.types.doubleType),
            sema.types.makeNullable(sema.types.stringType),
            sema.types.makeNullable(sema.types.intType),
            sema.types.makeNullable(sema.types.doubleType),
            sema.types.makeNullable(sema.types.floatType),
        ]
        for (callID, want) in zip(calls, expectedReturnTypes) {
            let bound = try #require(
                sema.bindings.exprType(for: callID),
                "maxOfOrNull call must carry a bound expression type"
            )
            #expect(
                bound == want,
                "maxOfOrNull result must be the selector's nullable return type; got \(sema.types.renderType(bound))"
            )
        }
    }

    /// A selector supplied as a function-typed value (not a lambda literal
    /// or callable reference) must still admit the HOF overloads — the
    /// fallback previously filtered every candidate out, left the call
    /// unbound, and emitted a dangling `maxOfOrNull` reference that failed
    /// at link time.
    @Test
    func iterableMaxOfOrNullBindsFunctionTypedSelectorArgument() throws {
        let source = """
        fun main() {
            val xs: Iterable<Int> = listOf(4, 5, 6)
            val intSelector = { x: Int -> x }
            val doubleSelector: (Int) -> Double = { x -> x.toDouble() }
            println(xs.maxOfOrNull(intSelector))
            println(xs.maxOfOrNull(doubleSelector))
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(
            !ctx.diagnostics.hasError,
            "function-typed selector arguments must resolve, got \(ctx.diagnostics.diagnostics)"
        )

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "maxOfOrNull", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 2, "Expected two user maxOfOrNull calls, got \(calls)")

        let expected: [SelectorReturn] = [.generic, .double]
        for (callID, want) in zip(calls, expected) {
            try Self.expectSelectorReturn(want, callID: callID, calleeName: "maxOfOrNull", sema: sema)
        }
    }
}
#endif
