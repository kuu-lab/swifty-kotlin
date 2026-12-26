#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct GenericFunInterfaceParameterLambdaInferenceTests {
    private func context(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            includeStdlib: false,
            stdlibLibraryPath: nil,
            allowDefaultStdlibLibrary: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    private func bundledStdlibContext(_ source: String) -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            includeStdlib: true,
            stdlibLibraryPath: CompilerOptions.defaultStdlibLibraryPath,
            allowDefaultStdlibLibrary: true
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test
    func lambdaBodyInfersGenericSamReturnType() throws {
        let ctx = context("""
        fun interface IFoo<T> { fun foo(): T }
        var state = ""
        fun <T> consume(foo: IFoo<T>) { foo.foo() }
        fun box(): String {
            consume { state = "OK" }
            return state
        }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected the lambda body to infer IFoo<Unit>: \(errors)")

        let sema = try #require(ctx.sema)
        let lambda = try #require(sema.bindings.samConversionExprs.first)
        let interfaceType = try #require(sema.bindings.samInterfaceType(for: lambda))
        guard case let .classType(interface) = sema.types.kind(of: interfaceType) else {
            Issue.record("Expected the lambda to retain its SAM interface type")
            return
        }
        #expect(interface.args == [.invariant(sema.types.unitType)])
    }

    @Test
    func genericSamParameterLambdaInfersFromSiblingValueArgument() throws {
        let ctx = context("""
        fun interface Converter<T, R> { fun convert(t: T): R }
        fun <T, R> apply(c: Converter<T, R>, t: T) = c.convert(t)
        fun inferLambda() = apply({ it }, 5)
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Sibling arguments must infer generic SAM type arguments: \(errors)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "apply", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.intType])
    }

    @Test
    func contravariantComparatorProjectionAcceptsGenericSamLambda() throws {
        let ctx = bundledStdlibContext("""
        fun <T> foo(comparator: kotlin.Comparator<in T>, a: T, b: T) = comparator.compare(a, b)
        fun main() { foo<Int>({ a, b -> a - b }, 42, 117) }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "A projected Comparator parameter must provide a concrete SAM shape: \(errors)")
        #expect(try #require(ctx.sema).bindings.samConversionExprs.count == 1)
    }

    @Test
    func invariantComparatorParameterAcceptsGenericSamLambda() throws {
        let ctx = bundledStdlibContext("""
        fun <T> foo(comparator: kotlin.Comparator<T>, a: T, b: T) = comparator.compare(a, b)
        fun main() { foo<Int>({ a, b -> a - b }, 42, 117) }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "An invariant Comparator parameter must provide a concrete SAM shape: \(errors)")
        #expect(try #require(ctx.sema).bindings.samConversionExprs.count == 1)
    }

    @Test
    func genericSamConstructorInfersFromSiblingValueArgument() throws {
        let ctx = context("""
        fun interface Converter<T, R> { fun convert(t: T): R }
        fun <T, R> apply(c: Converter<T, R>, t: T) = c.convert(t)
        fun inferConstructor() = apply(Converter { it }, "abc")
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Sibling arguments must infer generic SAM type arguments: \(errors)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "apply", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments == [sema.types.stringType, sema.types.stringType])
    }

    @Test
    func samConstructorValueSatisfiesExplicitGenericCallArgument() throws {
        // KUU-4027: `Sup { 3 }` is a value of type `Sup`; the argument check
        // must be `Sup <: Sup`, not `() -> Int <: Sup`.
        let ctx = context("""
        fun interface Sup { fun get(): Int }
        fun <T> takeIt(x: T): T = x
        fun main() {
            val s = takeIt<Sup>(Sup { 3 })
            s.get()
        }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "The SAM value must satisfy the explicit type argument: \(errors)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let supSymbol = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("Sup")]).first)
        let call = try #require(nameRefCallExprID(named: "takeIt", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments.count == 1)
        guard case let .classType(substituted) = binding.substitutedTypeArguments.first.flatMap({ sema.types.kind(of: $0) }) else {
            Issue.record("Expected the substituted type argument to be the interface type")
            return
        }
        #expect(substituted.classSymbol == supSymbol)
    }

    @Test
    func samConstructorValueInfersGenericCallTypeArgument() throws {
        // KUU-4027: without an explicit type argument the call's type variable
        // binds to the SAM interface, so the converted value stays callable as `Sup`.
        let ctx = context("""
        fun interface Sup { fun get(): Int }
        fun <T> takeIt(x: T): T = x
        fun main() {
            val s = takeIt(Sup { 3 })
            s.get()
        }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "The call must infer T = Sup and expose get(): \(errors)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let supSymbol = try #require(sema.symbols.lookupAll(fqName: [ctx.interner.intern("Sup")]).first)
        let call = try #require(nameRefCallExprID(named: "takeIt", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments.count == 1)
        guard case let .classType(substituted) = binding.substitutedTypeArguments.first.flatMap({ sema.types.kind(of: $0) }) else {
            Issue.record("Expected the inferred type argument to be the interface type")
            return
        }
        #expect(substituted.classSymbol == supSymbol)
    }

    @Test
    func samConstructorValueSatisfiesBundledGenericCallArgument() throws {
        let ctx = bundledStdlibContext("""
        fun interface Sup { fun get(): Int }
        fun main() {
            val lst = listOf<Sup>(Sup { 7 })
            println(lst[0].get())
            val inferred = listOf(Sup { 8 })
            println(inferred[0].get())
        }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "listOf<Sup>(Sup { 7 }) must type-check like kotlinc: \(errors)")
    }

    @Test(arguments: ["make", "Factory.make"])
    func annotatedSamInputInfersGenericFactoryResult(factory: String) throws {
        let ctx = context("""
        fun interface Key<T> { fun read(value: T): Int }
        class Holder<T>
        class Item(val value: Int)
        fun <T> make(key: Key<in T>): Holder<T> = Holder<T>()
        object Factory { fun <T> make(key: Key<in T>): Holder<T> = Holder<T>() }
        fun test() {
            val inferred = \(factory) { item: Item -> item.value }
            val exact: Holder<Item> = inferred
        }
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "The annotated SAM input must infer Holder<Item>: \(errors)")
    }

    @Test(arguments: [
        "Factory.make<Item> { value: String -> 1 }",
        "Factory.bounded<Int> { value: Int -> value }",
        "Factory.make(Other<Item> { value: Item -> 1 })",
    ])
    func annotatedSamInputRetainsConcreteTypesAndBounds(call: String) throws {
        let ctx = context("""
        interface Marker
        class Item: Marker
        fun interface Key<T> { fun read(value: T): Int }
        fun interface Other<T> { fun read(value: T): Int }
        class Holder<T>
        object Factory {
            fun <T> make(key: Key<in T>): Holder<T> = Holder<T>()
            fun <T: Marker> bounded(key: Key<in T>): Holder<T> = Holder<T>()
        }
        fun invalid() { \(call) }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError, "Typed SAM inputs must preserve explicit arguments and bounds")
    }

    @Test
    func explicitGenericSamArgumentStillChecksLambdaResult() throws {
        let ctx = context("""
        fun interface IFoo<T> { fun foo(): T }
        fun <T> consume(foo: IFoo<T>) {}
        fun invalid() { consume<String> { 42 } }
        """)
        try runSema(ctx)

        #expect(ctx.diagnostics.hasError, "An Int result must not satisfy IFoo<String>")
    }

    @Test
    func inferredGenericSamArgumentStillChecksTypeParameterBounds() throws {
        let ctx = context("""
        interface Marker
        fun interface IFoo<T> { fun foo(): T }
        fun <T : Marker> consume(foo: IFoo<T>) {}
        fun invalid() { consume { 42 } }
        """)
        try runSema(ctx)

        #expect(ctx.diagnostics.hasError, "Int must not satisfy the Marker bound")
    }

    @Test
    func explicitSamTypeArgumentsSkipLambdaReturnProbe() throws {
        // KUU-4332: when every interface type argument is explicit, the SAM
        // constructor must not run the speculative lambda-return probe. The
        // probe binds parameters to unresolved type parameters, and the
        // `error` types it caches for compound argument expressions leaked
        // into the real pass, failing `Box.of`'s type-variable inference.
        let ctx = context("""
        class Box<T : Any>(val v: T) {
            companion object {
                fun <T : Any> of(v: T): Box<T> = Box(v)
            }
        }
        fun interface Fn<T, R> { fun apply(x: T): R }
        fun main() {
            val a = Fn<Int, Box<Int>> { x -> Box.of(x + 10) }
        }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Explicit SAM type arguments must not leak probe errors: \(errors)")
    }
}

/// KSP-CAP-013: `resolveTypeRef` used to resolve an unqualified type name
/// (e.g. `Lazy` in `val x: Lazy<Int> = ...`) via a global short-name scan
/// across *all* packages, sorted by internal symbol ID, completely ignoring
/// lexical scope / import priority. Since `kotlin.properties.Lazy` (an
/// unrelated, zero-arity marker interface, not a default import) happens to
/// be registered before `kotlin.Lazy` (the real, one-arity `out T` interface
/// returned by `lazy`/`lazyOf`), the annotation resolved to the wrong symbol
/// and the return-type constraint against the correctly-typed `lazyOf`/`lazy`
/// call always failed with KSWIFTK-TYPE-0001.
@Suite
struct GenericFunctionExpectedTypeConstraintTests {
    @Test func localGenericParametersMustHaveDistinctNames() throws {
        let source = """
        fun bad(): Int {
            fun <T, T> repeated(): Int = 1
            return 1
        }
        fun badPairs(): Int {
            fun <A, B, A, B> repeated(): Int = 1
            return 1
        }
        fun <T> good(x: T): T {
            fun <T> shadow(y: T): T = y
            return shadow(x)
        }
        fun valid(): Int {
            fun <T, U> local(x: T, y: U): T = x
            return local(1, "ok")
        }
        @Suppress("REDECLARATION")
        fun quiet(): Int {
            fun <T, T> repeated(): Int = 1
            return 1
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.count == 3)
        #expect(errors.allSatisfy { $0.code == "KSWIFTK-SEMA-0436" })
    }


    /// Unqualified `Lazy` must never resolve to the unrelated
    /// `kotlin.properties.Lazy` marker interface, which is not a default
    /// import and declares no type parameters or `value` member.
    private func assertLocalIsRootKotlinLazy(
        named targetName: String,
        ctx: CompilationContext
    ) throws {
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let interner = ctx.interner

        let rootLazyFQName = ["kotlin", "Lazy"].map { interner.intern($0) }
        let legacyLazyFQName = ["kotlin", "properties", "Lazy"].map { interner.intern($0) }
        let rootLazySymbol = try #require(sema.symbols.lookup(fqName: rootLazyFQName))

        let mainBody = try #require(findMainBodyStatements(in: ast, interner: interner))
        var checked = false
        for exprID in mainBody {
            guard let expr = ast.arena.expr(exprID),
                  case let .localDecl(name, _, _, initializer, _, _, _) = expr,
                  interner.resolve(name) == targetName,
                  let initializer,
                  let boundType = sema.bindings.exprType(for: initializer)
            else { continue }

            guard case let .classType(classType) = sema.types.kind(of: boundType) else {
                Issue.record("Expected \(targetName) to bind to a class type, got \(sema.types.renderType(boundType))")
                continue
            }
            #expect(classType.classSymbol == rootLazySymbol)
            if let legacyLazySymbol = sema.symbols.lookup(fqName: legacyLazyFQName) {
                #expect(classType.classSymbol != legacyLazySymbol)
            }
            checked = true
        }
        #expect(checked, "Expected to find local declaration named \(targetName)")
    }

    private func findMainBodyStatements(
        in ast: ASTModule,
        interner: StringInterner
    ) -> [ExprID]? {
        for file in ast.files {
            for declID in file.topLevelDecls {
                guard let decl = ast.arena.decl(declID),
                      case let .funDecl(function) = decl,
                      function.name == KnownCompilerNames(interner: interner).main,
                      case let .block(statements, _) = function.body
                else { continue }
                return statements
            }
        }
        return nil
    }

    // MARK: - Consolidated runSema clean tests

    @Test
    func testRunSemaClean() throws {

        let sources: [String] = [
            // testLazyOfMatchesExplicitLazyExpectedType
            """
            package sample0

                    fun main() {
                        val x: Lazy<Int> = lazyOf(1)
                        println(x.value)
                    }

            """,
            // testLazyBlockMatchesExplicitLazyExpectedType
            """
            package sample1

                    fun main() {
                        val x: Lazy<Int> = lazy { 1 }
                        println(x.value)
                    }

            """,
            // testLazyModeMatchesExplicitLazyExpectedType
            """
            package sample2

                    fun main() {
                        val x: Lazy<Int> = lazy(LazyThreadSafetyMode.NONE) { 1 }
                        println(x.value)
                    }

            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in

            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)

            try runSema(ctx)

            _ = try #require(ctx.ast)

            _ = try #require(ctx.sema)


            // === testLazyOfMatchesExplicitLazyExpectedType ===

            do {

                let sample0Path = paths[0]


                let sample0Diagnostics = diagnosticsForPath(sample0Path, in: ctx)

                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: sample0Diagnostics)
                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: sample0Diagnostics)
                #expect(sample0Diagnostics.isEmpty, "Got: \(sample0Diagnostics)")

                try assertLocalIsRootKotlinLazy(named: "x", ctx: ctx)

            }

            // === testLazyBlockMatchesExplicitLazyExpectedType ===

            do {

                let sample1Path = paths[1]


                let sample1Diagnostics = diagnosticsForPath(sample1Path, in: ctx)

                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: sample1Diagnostics)
                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: sample1Diagnostics)
                #expect(sample1Diagnostics.isEmpty, "Got: \(sample1Diagnostics)")

                try assertLocalIsRootKotlinLazy(named: "x", ctx: ctx)

            }

            // === testLazyModeMatchesExplicitLazyExpectedType ===

            do {

                let sample2Path = paths[2]


                let sample2Diagnostics = diagnosticsForPath(sample2Path, in: ctx)

                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: sample2Diagnostics)
                assertNoDiagnostic("KSWIFTK-SEMA-0024", in: sample2Diagnostics)
                #expect(sample2Diagnostics.isEmpty, "Got: \(sample2Diagnostics)")

                try assertLocalIsRootKotlinLazy(named: "x", ctx: ctx)

            }

        }
    }

}
#endif
