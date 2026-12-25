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
        let ctx = try makeTestContext("""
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
        let ctx = try makeTestContext("""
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
        let ctx = try makeTestContext("""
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
        let ctx = try makeTestContext("""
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
        let ctx = try makeTestContext("""
        class CBox<out T>(val a: Any?) {
            fun f(key: @UnsafeVariance T): CBox<T> = CBox(key)
        }
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func declaredLocalTypeExpectationBindsConstructorParameters() throws {
        let ctx = try makeTestContext("""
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
        let ctx = try makeTestContext("""
        interface Holder
        class P<T>(val a: Any?) : Holder
        fun make(): Holder = P(1)
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(!errors.isEmpty, "P(1) without a usable expected type must not infer P<Any?>")
    }

    @Test func explicitConstructorTypeArgumentStillWins() throws {
        let ctx = try makeTestContext("""
        class P<T>(val a: Any?) {
            fun f(key: T): P<T> = P<T>(key)
        }
        """)
        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
    }

    /// Keep focused inference tests cheap; end-to-end diff cases own source
    /// injection as well.
    private func makeTestContext(_ source: String) throws -> CompilationContext {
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
#endif
