#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct OverloadResolutionByLambdaReturnTypeTests {

    @Test
    func bundledLambdaReturnAnnotationAndOverloadFromArtifact() throws {
        let source = """
        package golden.sema

        import kotlin.OptIn
        import kotlin.OverloadResolutionByLambdaReturnType
        import kotlin.experimental.ExperimentalTypeInference

        @OptIn(ExperimentalTypeInference::class)
        fun createMarker(): OverloadResolutionByLambdaReturnType = OverloadResolutionByLambdaReturnType()

        @OptIn(ExperimentalTypeInference::class)
        @OverloadResolutionByLambdaReturnType
        fun foo(block: () -> Int): Int = 1

        fun foo(block: () -> String): String = "s"

        fun test(): Int = foo { 42 }
        """
        TestStdlibCache.shared.prepare()
        let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        #expect(!ctx.options.includeStdlib)
        #expect(ctx.options.stdlibLibraryPath == artifact)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let markerSymbol = try #require(ctx.symbol("kotlin.OverloadResolutionByLambdaReturnType"))
        let marker = sema.types.make(.classType(ClassType(
            classSymbol: markerSymbol, args: [], nullability: .nonNull
        )))
        let intType = sema.types.make(.primitive(.int, .nonNull))
        let stringType = sema.types.stringType
        let candidates = sema.symbols.lookupAll(fqName: ["golden", "sema", "foo"].map(ctx.interner.intern))
            .compactMap { sema.symbols.functionSignature(for: $0) }
        #expect(candidates.count == 2)
        #expect(Set(candidates.map(\.returnType)) == Set([intType, stringType]))
        var markerCalls = 0
        var optInCalls = 0
        var chosenCalls = 0
        for (expression, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(expression),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let symbol = sema.symbols.symbol(binding.chosenCallee)
            else { continue }
            let name = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            switch name {
            case "kotlin.OverloadResolutionByLambdaReturnType.<init>":
                let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
                #expect(symbol.kind == .constructor)
                #expect(signature.parameterTypes.isEmpty)
                #expect(signature.returnType == marker)
                #expect(sema.bindings.exprTypes[expression] == marker)
                markerCalls += 1
            case "kotlin.OptIn.<init>":
                optInCalls += 1
            case "golden.sema.foo":
                let signature = try #require(sema.symbols.functionSignature(for: symbol.id))
                #expect(signature.returnType == intType)
                #expect(sema.bindings.exprTypes[expression] == intType)
                #expect(signature.parameterTypes.count == 1)
                let parameter = try #require(signature.parameterTypes.first)
                guard case let .functionType(function) = sema.types.kind(of: parameter) else {
                    Issue.record("Expected a function parameter")
                    continue
                }
                #expect(function.params.isEmpty)
                #expect(function.returnType == intType)
                chosenCalls += 1
            default:
                break
            }
        }
        #expect(markerCalls == 2)
        #expect(optInCalls == 2)
        #expect(chosenCalls == 1)
    }


    @Test
    func equivalentGenericLambdaParametersKeepOrdinaryArgumentSpecificity() throws {
        let ctx = try semaContext(from: """
            enum class TestMode { PUBLICATION }
            fun <T> pick(lock: Any?, initializer: () -> T): String = "lock"
            fun <T> pick(mode: TestMode, initializer: () -> T): T = initializer()

            fun test() {
                val positional = pick(TestMode.PUBLICATION) { 42 }
                val named = pick(mode = TestMode.PUBLICATION) { 42 }
                val explicit = pick<Int>(TestMode.PUBLICATION) { 42 }
                val initializer: () -> Int = { 42 }
                val stored = pick(TestMode.PUBLICATION, initializer)
                val result: Int = positional + named + explicit + stored
            }
            """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func equivalentGenericLambdaResultsUseCallArgumentOrder() throws {
        let ctx = try semaContext(from: """
        fun <T> choose(value: Any, build: () -> T): String = "broad"
        fun <T> choose(value: String, build: () -> T): String = "specific"
        fun <T> chooseDefault(prefix: String = "", value: Any, build: () -> T): String = "broad default"
        fun <T> chooseDefault(prefix: String = "", value: String, build: () -> T): String = "specific default"
        interface Broad
        class Narrow : Broad
        fun <T> chooseNominal(value: Broad, build: () -> T): String = "broad nominal"
        fun <T> chooseNominal(value: Narrow, build: () -> T): String = "specific nominal"
        fun test(text: String, other: Any, narrow: Narrow, broad: Broad) {
            val callback: () -> String = { "stored" }
            val a = choose(build = { "payload" }, value = text)
            val b = choose(value = text, build = { "payload" })
            val c = choose(text) { "payload" }
            val d = choose(build = { "payload" }, value = other)
            val e = choose(build = callback, value = text)
            val f = chooseDefault(build = { "payload" }, value = text)
            val g = chooseDefault(value = other, build = { "payload" })
            val h = chooseNominal(build = { "payload" }, value = narrow)
            val i = chooseNominal(build = { "payload" }, value = broad)
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let broad = try #require(ctx.symbol("Broad"))
        let narrow = try #require(ctx.symbol("Narrow"))
        func nominal(_ symbol: SymbolID) -> TypeID {
            sema.types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        }
        let expected: [(name: String, parameterIndex: Int, type: TypeID, mapping: [Int: Int])] = [
            ("choose", 0, sema.types.stringType, [0: 1, 1: 0]),
            ("choose", 0, sema.types.stringType, [0: 0, 1: 1]),
            ("choose", 0, sema.types.stringType, [0: 0, 1: 1]),
            ("choose", 0, sema.types.anyType, [0: 1, 1: 0]),
            ("choose", 0, sema.types.stringType, [0: 1, 1: 0]),
            ("chooseDefault", 1, sema.types.stringType, [0: 2, 1: 1]),
            ("chooseDefault", 1, sema.types.anyType, [0: 1, 1: 2]),
            ("chooseNominal", 0, nominal(narrow), [0: 1, 1: 0]),
            ("chooseNominal", 0, nominal(broad), [0: 1, 1: 0]),
        ]
        let calls = sema.bindings.callBindings.compactMap { expression, binding -> (Int, ExprID, CallBinding, String)? in
            guard let range = ast.arena.exprRange(expression),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  let info = sema.symbols.symbol(binding.chosenCallee) else { return nil }
            let name = ctx.interner.resolve(info.name)
            guard ["choose", "chooseDefault", "chooseNominal"].contains(name) else { return nil }
            return (range.start.offset, expression, binding, name)
        }.sorted { $0.0 < $1.0 }
        try #require(calls.count == expected.count)
        for (call, row) in zip(calls, expected) {
            let signature = try #require(sema.symbols.functionSignature(for: call.2.chosenCallee))
            #expect(call.3 == row.name)
            #expect(signature.parameterTypes[row.parameterIndex] == row.type)
            #expect(call.2.parameterMapping == row.mapping)
            #expect(call.2.substitutedTypeArguments == [sema.types.stringType])
            #expect(sema.bindings.exprTypes[call.1] == sema.types.stringType)
        }
    }

    @Test
    func equivalentGenericLambdaResultsKeepGenuineNamedArgumentAmbiguity() throws {
        let ctx = try semaContext(from: """
        interface Left
        interface Right
        class Both : Left, Right
        fun <T> choose(value: Left, build: () -> T): String = "left"
        fun <T> choose(value: Right, build: () -> T): String = "right"
        fun test(value: Both): String = choose(build = { "payload" }, value = value)
        """, expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0003").count == 1)
    }

    @Test
    func distinctLambdaResultContractsStillRequireDisambiguation() throws {
        let ctx = try semaContext(from: """
            enum class TestMode { PUBLICATION }
            fun pick(mode: TestMode, initializer: () -> Int): Int = initializer()
            fun pick(mode: TestMode, initializer: () -> String): String = initializer()

            fun test() {
                val ambiguous = pick(TestMode.PUBLICATION) { 42 }
            }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0003")], includeStdlib: false)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0003").count == 1)
    }

    @Test(arguments: [false, true])
    func annotationRefinesAgainstInstantiatedGenericResult(ambiguous: Bool) throws {
        let competingResult = ambiguous ? "Any" : "String"
        let ctx = try semaContext(
            from: [
                """
                package kotlin

                import kotlin.reflect.KClass
                annotation class OptIn(vararg val markerClass: KClass<out Annotation>)
                annotation class OverloadResolutionByLambdaReturnType
                """,
                """
                package kotlin.experimental
                annotation class ExperimentalTypeInference
                """,
                """
                import kotlin.OptIn
                import kotlin.OverloadResolutionByLambdaReturnType
                import kotlin.experimental.ExperimentalTypeInference

                class Tag<T>

                @OptIn(ExperimentalTypeInference::class)
                @OverloadResolutionByLambdaReturnType
                fun <T> pick(seed: Tag<T>, block: () -> T): Int = 1

                @OptIn(ExperimentalTypeInference::class)
                @OverloadResolutionByLambdaReturnType
                fun <T> pick(seed: Tag<T>, block: () -> \(competingResult)): String = "other"

                fun test(): Int = pick(Tag<Int>()) { 2 }
                """,
            ],
            expecting: ambiguous ? [.anySeverity("KSWIFTK-SEMA-0003")] : [],
            bundledStdlibFiles: ["kotlin/Annotation.kt"]
        )
        if ambiguous {
            #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0003").count == 1)
        }
    }

    @Test
    func annotationRefinementStillSelectsMostSpecificCompatibleOverload() throws {
        _ = try semaContext(
            from: """
            import kotlin.experimental.ExperimentalTypeInference

            class FloatChoice
            class DoubleChoice
            class GenericChoice

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T> Iterable<T>.choose(selector: (T) -> Float): FloatChoice = FloatChoice()

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T> Iterable<T>.choose(selector: (T) -> Double): DoubleChoice = DoubleChoice()

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun <T, R : Comparable<R>> Iterable<T>.choose(selector: (T) -> R): GenericChoice = GenericChoice()

            fun test(singles: Iterable<Float>, doubles: Iterable<Double>, strings: Iterable<String>) {
                val single = singles.choose { it }
                val double = doubles.choose { it }
                val generic = strings.choose { it }
                val explicitGeneric = singles.choose<Float, Float> { it }
                val expectedSingle: FloatChoice = single
                val expectedDouble: DoubleChoice = double
                val expectedGeneric: GenericChoice = generic
                val expectedExplicitGeneric: GenericChoice = explicitGeneric
            }
            """,
            includeStdlib: true
        )
    }

    @Test
    func annotationRefinementPrefersUnannotatedOverloadWhenSpecificityTies() throws {
        _ = try semaContext(
            from: """
            import kotlin.experimental.ExperimentalTypeInference

            @OptIn(ExperimentalTypeInference::class)
            @OverloadResolutionByLambdaReturnType
            fun pick(selector: () -> Int): Int = 1

            fun pick(selector: () -> String): String = "unannotated"

            fun test() {
                val result = pick { throw IllegalStateException("not invoked by pick") }
                val expected: String = result
            }
            """,
            includeStdlib: true
        )
    }

    @Test func testOverloadResolutionByLambdaReturnTypeSema() throws {
        let sources: [String] = [
            // testUnannotatedLambdaReturnTypeOverloadsRemainAmbiguous
            """
            package sample0
                    fun foo(block: () -> Int): Int = 1
                    fun foo(block: () -> String): String = "s"

                    fun test(): Int = foo { 42 }

            """,

            // testAnnotatedLambdaReturnTypeOverloadSelectsMatchingTopLevelOverload
            """
            package sample1
                    import kotlin.OptIn
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.experimental.ExperimentalTypeInference

                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    fun foo(block: () -> Int): Int = 1
                    fun foo(block: () -> String): String = "s"

                    fun test(): Int = foo { 42 }

            """,

            // testAnnotatedLambdaReturnTypeOverloadCanSelectNonAnnotatedCandidate
            """
            package sample2
                    import kotlin.OptIn
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.experimental.ExperimentalTypeInference

                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    fun foo(block: () -> Int): Int = 1
                    fun foo(block: () -> String): String = "s"

                    fun test(): String = foo { "x" }

            """,

            // testDifferentLambdaInputShapesRemainAmbiguous
            """
            package sample3
                    import kotlin.OptIn
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.experimental.ExperimentalTypeInference

                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    fun foo(block: (Int) -> Int): Int = 1
                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    fun foo(block: (String) -> Int): String = "s"

                    fun test() = foo { 42 }

            """,

            // testMultipleLambdaArgumentsRemainAmbiguous
            """
            package sample4
                    import kotlin.OptIn
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.experimental.ExperimentalTypeInference

                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    fun foo(a: () -> Int, b: () -> String): Int = 1
                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    fun foo(a: () -> Int, b: () -> Int): String = "s"

                    fun test() = foo({ 42 }, { "x" })

            """,

            // testImplicitItParameterOverloadAmbiguityIsDetected
            """
            package sample5
                    fun process(block: (Int) -> String) = block(1)
                    fun process(block: (String) -> Int) = block("a")

                    val result = process { it }

            """,

            // testExplicitlyTypedLambdaParameterResolvesDespiteDifferingCandidateShapes
            """
            package sample6
                    fun process(block: (Int) -> String) = block(1)
                    fun process(block: (String) -> Int) = block("a")

                    val result: String = process { x: Int -> x.toString() }

            """,

            // testCallableReferenceStillResolvesNormally
            """
            package sample7
                    import kotlin.OptIn
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.experimental.ExperimentalTypeInference

                    fun provideInt(): Int = 1

                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    fun foo(block: () -> Int): Int = 1
                    fun foo(block: () -> String): String = "s"

                    fun test(): Int = foo(::provideInt)

            """,

            // testMemberCallRefinesByLambdaReturnType
            """
            package sample8
                    import kotlin.OptIn
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.experimental.ExperimentalTypeInference

                    class Host {
                        @OptIn(ExperimentalTypeInference::class)
                        @OverloadResolutionByLambdaReturnType
                        fun foo(block: () -> Int): Int = 1

                        fun foo(block: () -> String): String = "s"
                    }

                    fun test(host: Host): Int = host.foo { 42 }

            """,

            // testSafeMemberCallRefinesByLambdaReturnType
            """
            package sample9
                    import kotlin.OptIn
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.experimental.ExperimentalTypeInference

                    class Host {
                        @OptIn(ExperimentalTypeInference::class)
                        @OverloadResolutionByLambdaReturnType
                        fun foo(block: () -> Int): Int = 1

                        fun foo(block: () -> String): String = "s"
                    }

                    fun test(host: Host?): Int? = host?.foo { 42 }

            """,

            // testExtensionCallRefinesByLambdaReturnType
            """
            package sample10
                    import kotlin.OptIn
                    import kotlin.OverloadResolutionByLambdaReturnType
                    import kotlin.experimental.ExperimentalTypeInference

                    class Host

                    @OptIn(ExperimentalTypeInference::class)
                    @OverloadResolutionByLambdaReturnType
                    fun Host.foo(block: () -> Int): Int = 1

                    fun Host.foo(block: () -> String): String = "s"

                    fun test(host: Host): Int = host.foo { 42 }

            """,

            // testParenthesizedLambdaConstructorOverloadRemainsAmbiguous
            """
            package sample11
                    class Foo(vararg val strings: () -> String, var result: String = "primary") {
                        constructor(unit: () -> Unit) : this() { result = "secondary" }
                    }

                    fun test() {
                        Foo { "" }
                        Foo { Unit }
                        Foo({ "" })
                        Foo({ Unit })
                    }

            """
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0003", atLeast: true)], includeStdlib: true)

        // testUnannotatedLambdaReturnTypeOverloadsRemainAmbiguous
        do {
            let samplePath = ctx.inputPath()
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(
                sampleDiags.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1,
                "Expected ambiguous overload resolution without annotation, got: \(sampleDiags)"
            )
        }
        // testAnnotatedLambdaReturnTypeOverloadSelectsMatchingTopLevelOverload
        do {
            let samplePath = ctx.inputPath(1)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(sampleDiags.isEmpty, "Expected annotated overload to resolve cleanly, got: \(sampleDiags)")
        }
        // testAnnotatedLambdaReturnTypeOverloadCanSelectNonAnnotatedCandidate
        do {
            let samplePath = ctx.inputPath(2)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(sampleDiags.isEmpty, "Expected refinement to keep the matching non-annotated overload, got: \(sampleDiags)")
        }
        // testDifferentLambdaInputShapesRemainAmbiguous
        do {
            let samplePath = ctx.inputPath(3)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(
                sampleDiags.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1,
                "Expected ambiguity when lambda parameter shapes differ, got: \(sampleDiags)"
            )
        }
        // testMultipleLambdaArgumentsRemainAmbiguous
        do {
            let samplePath = ctx.inputPath(4)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(
                sampleDiags.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1,
                "Expected ambiguity when multiple lambda return types participate, got: \(sampleDiags)"
            )
        }
        // testImplicitItParameterOverloadAmbiguityIsDetected
        do {
            let samplePath = ctx.inputPath(5)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(
                sampleDiags.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1,
                "Expected a clean ambiguity diagnostic (DEBT-SEMA-004), got: \(sampleDiags)"
            )
            #expect(
                sampleDiags.filter { $0.code == "KSWIFTK-SEMA-0022" }.count == 1,
                "Expected the unresolved 'it' reference cascade, got: \(sampleDiags)"
            )
            #expect(
                sampleDiags.filter { $0.code == "KSWIFTK-SEMA-0002" }.isEmpty,
                "Expected no additional no-viable-overload cascade once ambiguity is detected directly, got: \(sampleDiags)"
            )
        }
        // testExplicitlyTypedLambdaParameterResolvesDespiteDifferingCandidateShapes
        do {
            let samplePath = ctx.inputPath(6)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(
                sampleDiags.isEmpty,
                "Expected an explicitly-typed lambda parameter to disambiguate normally, got: \(sampleDiags)"
            )
        }
        // testCallableReferenceStillResolvesNormally
        do {
            let samplePath = ctx.inputPath(7)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(sampleDiags.isEmpty, "Expected callable reference overload resolution to keep working, got: \(sampleDiags)")
        }
        // testMemberCallRefinesByLambdaReturnType
        do {
            let samplePath = ctx.inputPath(8)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(sampleDiags.isEmpty, "Expected member-call refinement to resolve cleanly, got: \(sampleDiags)")
        }
        // testSafeMemberCallRefinesByLambdaReturnType
        do {
            let samplePath = ctx.inputPath(9)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(sampleDiags.isEmpty, "Expected safe member-call refinement to resolve cleanly, got: \(sampleDiags)")
        }
        // testExtensionCallRefinesByLambdaReturnType
        do {
            let samplePath = ctx.inputPath(10)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            #expect(sampleDiags.isEmpty, "Expected extension-call refinement to resolve cleanly, got: \(sampleDiags)")
        }
        // testParenthesizedLambdaConstructorOverloadRemainsAmbiguous
        do {
            let samplePath = ctx.inputPath(11)
            let sampleDiags = diagnosticsForPath(samplePath, in: ctx)

            // The trailing-lambda calls resolve to the `() -> Unit`
            // secondary constructor, matching kotlinc; only the two
            // parenthesized lambda calls are ambiguous.
            #expect(
                sampleDiags.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 2,
                "Expected ambiguity on both parenthesized lambda calls, got: \(sampleDiags)"
            )
            #expect(
                sampleDiags.filter { $0.severity == .error }.count == 2,
                "Expected no diagnostics beyond the two ambiguity errors, got: \(sampleDiags)"
            )
        }
    }



    // Fixed (DEBT-SEMA-004, migrated from Tests/SharedFixtures/Kotlin/error_type_inference.kt / DEBT-DIFF-006):
    // Neither candidate is annotated with @OverloadResolutionByLambdaReturnType, and the lambda body
    // only reads the implicit `it` parameter, so its shape can't be fixed before an overload is picked.
    // kotlinc 2.4.0 rejects this with:
    //   error: overload resolution ambiguity between candidates:
    //   fun process(block: (Int) -> String): String
    //   fun process(block: (String) -> Int): Int
    //   error: unresolved reference 'it'.
    // kswiftc now detects the ambiguity directly (KSWIFTK-SEMA-0003) instead of only cascading a
    // "no viable overload" from the unresolved `it` reference. The unresolved-`it` diagnostic itself
    // still fires -- the lambda body is checked before an overload can be chosen, exactly like
    // kotlinc's own second error line above -- but resolution stops there rather than additionally
    // reporting "no viable overload" once every candidate's arity mismatches the resulting `() -> _`
    // fallback type.




    // Companion case for DEBT-SEMA-004: an explicitly-typed lambda parameter carries its own
    // type regardless of what the surviving candidates expect, so there is no implicit-`it`
    // ambiguity to detect -- normal argument-type matching picks the one candidate whose
    // parameter type accepts it, exactly like kotlinc.


    // KUU-3834 (false positive): the JetBrains box test
    // `codegen/box/inference/varargInConstructor.kt` enables
    // `// LANGUAGE: +EagerLambdaAnalysis, +UnitConversionsOnArbitraryExpressions, ...`, under
    // which `Foo({ "" })`/`Foo({ Unit })` resolve to distinct constructor overloads. Default
    // kotlinc 2.4.20 (no experimental flags) instead reports `overload resolution ambiguity`
    // on both parenthesized calls -- identical to kswiftc's two KSWIFTK-SEMA-0003 diagnostics.
    // The trailing-lambda calls bind only to the last parameter, so `result: String` keeps the
    // primary constructor inapplicable and `() -> Unit` resolves both `Foo { ... }` forms.




}

extension OverloadResolverTests {
    @Test func testLowPriorityCandidateYieldsToLessSpecificRegularCandidate() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType
        let stringType = types.stringType

        let lowPriority = defineSymbol(
            kind: .function,
            name: "priority",
            suffix: "lowPrioritySpecific",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [intType], returnType: stringType),
            for: lowPriority
        )
        symbols.setAnnotations(
            [MetadataAnnotationRecord(annotationFQName: "kotlin.internal.LowPriorityInOverloadResolution")],
            for: lowPriority
        )

        let regularPriority = defineSymbol(
            kind: .function,
            name: "priority",
            suffix: "regularPriorityGeneral",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [anyType], returnType: stringType),
            for: regularPriority
        )

        let resolved = resolver.resolveCall(
            candidates: [lowPriority, regularPriority],
            call: CallExpr(
                range: makeRange(start: 700, end: 710),
                calleeName: interner.intern("priority"),
                args: [CallArg(type: intType)]
            ),
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == regularPriority)
        #expect(resolved.diagnostic == nil)
    }

    @Test func testSamePriorityCandidatesRemainAmbiguousAfterLowerPriorityCandidateIsRemoved() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let anyType = types.anyType

        func makeCandidate(_ suffix: String, parameterType: TypeID) -> SymbolID {
            let candidate = defineSymbol(
                kind: .function,
                name: "ambiguousPriority",
                suffix: suffix,
                symbols: symbols,
                interner: interner
            )
            symbols.setFunctionSignature(
                FunctionSignature(parameterTypes: [parameterType], returnType: intType),
                for: candidate
            )
            return candidate
        }

        let firstRegular = makeCandidate("firstRegular", parameterType: intType)
        let secondRegular = makeCandidate("secondRegular", parameterType: intType)
        let lowPriority = makeCandidate("lowPriority", parameterType: anyType)
        symbols.setAnnotations(
            [MetadataAnnotationRecord(annotationFQName: "kotlin.internal.LowPriorityInOverloadResolution")],
            for: lowPriority
        )

        let resolved = resolver.resolveCall(
            candidates: [firstRegular, secondRegular, lowPriority],
            call: CallExpr(
                range: makeRange(start: 711, end: 724),
                calleeName: interner.intern("ambiguousPriority"),
                args: [CallArg(type: intType)]
            ),
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == nil)
        #expect(resolved.diagnostic?.code == "KSWIFTK-SEMA-0003")
    }

    @Test func testInapplicableLowPriorityCandidateDoesNotAffectRegularCandidate() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let booleanType = types.make(.primitive(.boolean, .nonNull))
        let anyType = types.anyType

        let lowPriority = defineSymbol(
            kind: .function,
            name: "inapplicableLowPriority",
            suffix: "lowPriorityBoolean",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [booleanType], returnType: intType),
            for: lowPriority
        )
        symbols.setAnnotations(
            [MetadataAnnotationRecord(annotationFQName: "kotlin.internal.LowPriorityInOverloadResolution")],
            for: lowPriority
        )

        let regularPriority = defineSymbol(
            kind: .function,
            name: "inapplicableLowPriority",
            suffix: "regularPriorityAny",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [anyType], returnType: intType),
            for: regularPriority
        )

        let resolved = resolver.resolveCall(
            candidates: [lowPriority, regularPriority],
            call: CallExpr(
                range: makeRange(start: 725, end: 742),
                calleeName: interner.intern("inapplicableLowPriority"),
                args: [CallArg(type: intType)]
            ),
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == regularPriority)
        #expect(resolved.diagnostic == nil)
    }

    @Test func testLowPriorityCandidateRemainsWhenRegularPriorityCandidatesAreInapplicable() {
        let (resolver, types, symbols, interner, ctx) = makeEnv()
        let intType = types.make(.primitive(.int, .nonNull))
        let booleanType = types.make(.primitive(.boolean, .nonNull))

        let lowPriority = defineSymbol(
            kind: .function,
            name: "onlyApplicablePriority",
            suffix: "lowPriorityInt",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [intType], returnType: intType),
            for: lowPriority
        )
        symbols.setAnnotations(
            [MetadataAnnotationRecord(annotationFQName: "kotlin.internal.LowPriorityInOverloadResolution")],
            for: lowPriority
        )

        let regularPriority = defineSymbol(
            kind: .function,
            name: "onlyApplicablePriority",
            suffix: "regularPriorityBoolean",
            symbols: symbols,
            interner: interner
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [booleanType], returnType: intType),
            for: regularPriority
        )

        let resolved = resolver.resolveCall(
            candidates: [lowPriority, regularPriority],
            call: CallExpr(
                range: makeRange(start: 743, end: 761),
                calleeName: interner.intern("onlyApplicablePriority"),
                args: [CallArg(type: intType)]
            ),
            expectedType: nil,
            ctx: ctx
        )

        #expect(resolved.chosenCallee == lowPriority)
        #expect(resolved.diagnostic == nil)
    }
}
#endif
