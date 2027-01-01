#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

extension CompilerCoreTests {

    @Test func testP570Sema() throws {
        let sources: [String] = [
            // testInvokeOperatorResolvesForTopLevelPropertyCallee
            """
            package sample0
                    class Adder {
                        operator fun invoke(x: Int): Int = x + 1
                    }
                    val globalAdder: Adder = Adder()
                    fun use(): Int = globalAdder(41)

            """,

            // testInvokeOperatorResolvesForObjectSingletonCallee
            """
            package sample1
                    object Incrementer {
                        operator fun invoke(x: Int): Int = x + 1
                    }
                    fun use(): Int = Incrementer(41)

            """,

            // testInvokeOperatorResolvesForExpressionResultCallee
            """
            package sample2
                    class Adder {
                        operator fun invoke(x: Int): Int = x + 1
                    }
                    fun makeAdder(): Adder = Adder()
                    fun use(): Int = makeAdder()(41)

            """,

            // testNonOperatorInvokeDoesNotResolveCallSyntax
            """
            package sample3
                    class Adder {
                        fun invoke(x: Int): Int = x + 1
                    }
                    fun use(): Int {
                        val adder: Adder = Adder()
                        return adder(41)
                    }

            """
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0023", atLeast: true)], includeStdlib: true)

        // testInvokeOperatorResolvesForTopLevelPropertyCallee

        do {
            let sample0Path = ctx.inputPath()
            let sampleDiags = diagnosticsForPath(sample0Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)

        }
        // testInvokeOperatorResolvesForObjectSingletonCallee

        do {
            let sample1Path = ctx.inputPath(1)
            let sampleDiags = diagnosticsForPath(sample1Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)

        }
        // testInvokeOperatorResolvesForExpressionResultCallee

        do {
            let sample2Path = ctx.inputPath(2)
            let sampleDiags = diagnosticsForPath(sample2Path, in: ctx)


                    assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
                    assertNoDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)

        }
        // testNonOperatorInvokeDoesNotResolveCallSyntax

        do {
            let sample3Path = ctx.inputPath(3)
            let sampleDiags = diagnosticsForPath(sample3Path, in: ctx)


                    assertHasDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)

        }
    }

    // `.invoke(...)` on a bare/extension function-typed value
    // (KSWIFTK-SEMA-0024, "Unresolved member function 'invoke'") and a bare
    // call on an extension-function-typed value with the receiver passed
    // positionally (KSWIFTK-SEMA-0002, "No viable overload found for call").
    @Test func testFunctionTypeInvokeAndPositionalReceiverCallSema() throws {
        let sources: [String] = [
            // testInvokeMemberCallOnBareFunctionType
            """
            package sample0
                    fun use(): Int {
                        val f: (Int) -> Int = { it * 2 }
                        return f.invoke(3)
                    }

            """,

            // testInvokeMemberCallOnExtensionFunctionType
            """
            package sample1
                    fun use(): Int {
                        val ef: Int.(Int) -> Int = { this + it }
                        return ef.invoke(5, 6)
                    }

            """,

            // testPositionalReceiverBareCallOnExtensionFunctionType
            """
            package sample2
                    fun use(): Int {
                        val ef: Int.(Int) -> Int = { this + it }
                        return ef(3, 4)
                    }

            """,

            // testAmbientReceiverBareCallStillWorksAlongsidePositionalForm
            """
            package sample3
                    fun use(): Int {
                        val ef: Int.(Int) -> Int = { this + it }
                        return with(10) { ef(3, 4) + ef(5) }
                    }

            """,

            // testMissingReceiverInvokeMemberCallIsRejected
            """
            package sample4
                    fun use(): Int {
                        val ef: Int.(Int) -> Int = { this + it }
                        return ef.invoke(6)
                    }

            """,
            // A callable value lacking a value argument retains the missing-parameter diagnostic.
            """
            package sample5
                    fun use(): Int {
                        val f: (Int, Int) -> Int = { a, b -> a + b }
                        return f(1)
                    }

            """
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: true)

        // testInvokeMemberCallOnBareFunctionType
        do {
            let sample0Path = ctx.inputPath()
            let sampleDiags = diagnosticsForPath(sample0Path, in: ctx)

            assertNoDiagnostic("KSWIFTK-SEMA-0024", in: sampleDiags)
            assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
        }

        // testInvokeMemberCallOnExtensionFunctionType
        do {
            let sample1Path = ctx.inputPath(1)
            let sampleDiags = diagnosticsForPath(sample1Path, in: ctx)

            assertNoDiagnostic("KSWIFTK-SEMA-0024", in: sampleDiags)
            assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
        }

        // testPositionalReceiverBareCallOnExtensionFunctionType
        do {
            let sample2Path = ctx.inputPath(2)
            let sampleDiags = diagnosticsForPath(sample2Path, in: ctx)

            assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
        }

        // testAmbientReceiverBareCallStillWorksAlongsidePositionalForm
        do {
            let sample3Path = ctx.inputPath(3)
            let sampleDiags = diagnosticsForPath(sample3Path, in: ctx)

            assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
        }

        // testMissingReceiverInvokeMemberCallIsRejected
        do {
            let sample4Path = ctx.inputPath(4)
            let sampleDiags = diagnosticsForPath(sample4Path, in: ctx)

            assertHasDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
        }

        do {
            let sample5Path = ctx.inputPath(5)
            let sampleDiags = diagnosticsForPath(sample5Path, in: ctx)
            assertHasDiagnostic("KSWIFTK-SEMA-0480", in: sampleDiags)
        }
    }

}

extension CompilerCoreTests {

    @Test func testBuildASTParsesExtensionFunctionReceiverType() throws {
        let source = """
        fun String.echo(): String = this
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let firstFile = try #require(ast.files.first)
        let firstDeclID = try #require(firstFile.topLevelDecls.first)
        let decl = try #require(ast.arena.decl(firstDeclID))
        guard case let .funDecl(funDecl) = decl else {
            Issue.record("Expected function declaration")
            return
        }

        #expect(funDecl.name != .invalid)
        let receiverTypeID = try #require(funDecl.receiverType)
        let receiverType = try #require(ast.arena.typeRef(receiverTypeID))
        if case let .named(path, _, nullable) = receiverType {
            #expect(!(nullable))
            #expect(path.count == 1)
            #expect(path == [KnownCompilerNames(interner: ctx.interner).string])
        } else {
            Issue.record("Expected named receiver type")
        }
    }


    @Test func testBuildASTParsesNullableExtensionFunctionReceiverType() throws {
        let source = """
        fun String?.echoNullable(): String = this ?: ""
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let firstFile = try #require(ast.files.first)
        let firstDeclID = try #require(firstFile.topLevelDecls.first)
        let decl = try #require(ast.arena.decl(firstDeclID))
        guard case let .funDecl(funDecl) = decl else {
            Issue.record("Expected function declaration")
            return
        }

        let receiverTypeID = try #require(funDecl.receiverType)
        let receiverType = try #require(ast.arena.typeRef(receiverTypeID))
        if case let .named(path, _, nullable) = receiverType {
            #expect(nullable)
            #expect(path.count == 1)
            #expect(path == [KnownCompilerNames(interner: ctx.interner).string])
        } else {
            Issue.record("Expected named receiver type")
        }
    }


    @Test func testExtensionInvokeOperatorResolvesForCallSyntax() throws {
        let sources: [String] = [
            // testExtensionInvokeOperatorResolvesForStringReceiver
            """
            package sample0
                    operator fun String.invoke(n: Int): String = repeat(n)
                    fun use(): String = "xy"(2)

            """,

            // testExtensionInvokeOperatorResolvesForUserClassReceiver
            """
            package sample1
                    class Box(val v: Int)
                    operator fun Box.invoke(k: Int): Int = v * k
                    fun use(): Int = Box(5)(2)

            """,

            // testNonOperatorExtensionInvokeDoesNotResolveCallSyntax
            """
            package sample2
                    fun String.invoke(n: Int): String = repeat(n)
                    fun use(): String {
                        val s = "xy"
                        return s(2)
                    }

            """,
        ]

        let ctx = try semaContext(from: sources, expecting: [.anySeverity("KSWIFTK-SEMA-0023", atLeast: true)], includeStdlib: true)

        // testExtensionInvokeOperatorResolvesForStringReceiver
        do {
            let sample0Path = ctx.inputPath()
            let sampleDiags = diagnosticsForPath(sample0Path, in: ctx)
            assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
            assertNoDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)
        }
        // testExtensionInvokeOperatorResolvesForUserClassReceiver
        do {
            let sample1Path = ctx.inputPath(1)
            let sampleDiags = diagnosticsForPath(sample1Path, in: ctx)
            assertNoDiagnostic("KSWIFTK-SEMA-0002", in: sampleDiags)
            assertNoDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)
        }
        // testNonOperatorExtensionInvokeDoesNotResolveCallSyntax
        do {
            let sample2Path = ctx.inputPath(2)
            let sampleDiags = diagnosticsForPath(sample2Path, in: ctx)
            assertHasDiagnostic("KSWIFTK-SEMA-0023", in: sampleDiags)
        }
    }
}

/// Kotlin lets an object share its name with a top-level function; Compose
/// pairs `object MaterialTheme` with `fun MaterialTheme(...)`. The symbol
/// table let functions coexist with classes but not with objects, so the
/// second declaration reused the first one's symbol and both
/// `Theme { ... }` (KSWIFTK-SEMA-0023) and `Theme.member` (KSWIFTK-SEMA-0024)
/// failed to resolve.
@Suite
struct ObjectFunctionNameCoexistenceTests {
    @Test(arguments: [true, false])
    func objectAndSameNamedFunctionBothResolve(objectFirst: Bool) throws {
        let object = """
            object Theme {
                val computed: String get() = "computed"
            }
            """
        let function = "fun Theme(content: () -> Unit) { content() }"
        _ = try semaContext(from: """
            package fixture
            \(objectFirst ? object : function)
            \(objectFirst ? function : object)
            fun use(): String {
                var result = ""
                Theme { result = Theme.computed }
                return result
            }
            """, includeStdlib: true)
    }

    @Test
    func annotationClassAndSameNamedFunctionBothResolve() throws {
        _ = try semaContext(from: """
            annotation class Marker
            fun Marker(value: Int): Int = value
            @Marker fun use(): Int = Marker(1)
            """, includeStdlib: true)
    }
}

/// A for-loop over a Map subtype always took Map.Entry<K, V> as its element
/// type, even when Sema selected a user-declared iterator() operator whose
/// next() returns something else. Only the stdlib Map iterator yields entries.
@Suite
struct MapUserIteratorLoopElementTypeTests {
    @Test
    func userIteratorOnMapSubtypeDecidesLoopElementType() throws {
        _ = try semaContext(from: """
            class Tags(private val backing: Map<String, Int>) : Map<String, Int> by backing {
                operator fun iterator(): Iterator<String> = backing.keys.iterator()
            }

            fun use(tags: Tags): Int {
                var total = 0
                for (tag in tags) {
                    val name: String = tag
                    total += name.length
                }
                return total
            }
            """, includeStdlib: true)
    }

    @Test
    func stdlibMapIteratorStillYieldsEntries() throws {
        _ = try semaContext(from: """
            fun use(values: Map<String, Int>): Int {
                var total = 0
                for (entry in values) {
                    val key: String = entry.key
                    total += key.length + entry.value
                }
                for ((key, value) in values) total += key.length + value
                return total
            }
            """, includeStdlib: true)
    }
}

@Suite
struct SequenceBuilderExtensionElementTypesTests {
    @Test
    func sequenceBuilderSelectsElementTypesFromTheMatchingScope() throws {
        let ctx = try semaContext(
            from: """
                fun SequenceScope<String>.emitString() {}

                fun implicitBuilder() = sequence { emitString() }
                fun explicitBuilder() = sequence { this.emitString() }
                fun nestedLambdaBuilder() = sequence {
                    listOf(1).forEach { emitString() }
                }

                object ExtensionHost {
                    fun SequenceScope<String>.emitFromMemberExtension() {}
                }
                fun memberExtensionBuilder() = sequence {
                    with(ExtensionHost) { emitFromMemberExtension() }
                }

                fun nestedSequenceBuilder() = sequence {
                    sequence<String> { emitString() }
                    yield(1)
                }

                """,
            includeStdlib: true
        )

        try expectElementType("implicitBuilder", equals: "String", in: ctx)
        try expectElementType("explicitBuilder", equals: "String", in: ctx)
        try expectElementType("nestedLambdaBuilder", equals: "String", in: ctx)
        try expectElementType("memberExtensionBuilder", equals: "String", in: ctx)
        try expectElementType("nestedSequenceBuilder", equals: "Int", in: ctx)
    }

    @Test(arguments: ["starProjectionCall()", "ordinaryCall()"])
    func sequenceBuilderRequiresAnElementTypeConstraint(_ body: String) throws {
        let ctx = try semaContext(
            from: """
                fun SequenceScope<*>.starProjectionCall() {}
                fun ordinaryCall() {}
                fun result() = sequence { \(body) }
                """,
            expecting: [.error(atLeast: true)],
            includeStdlib: true
        )
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.message.lowercased().contains("infer")
        })
    }

    private func expectElementType(
        _ functionName: String,
        equals expectedType: String,
        in context: CompilationContext
    ) throws {
        let sema = try #require(context.sema)
        let function = try #require(sema.symbols.lookup(fqName: [context.interner.intern(functionName)]))
        let signature = try #require(sema.symbols.functionSignature(for: function))
        guard case let .classType(resultType) = sema.types.kind(of: signature.returnType) else {
            Issue.record("Expected a class result for \(functionName)")
            return
        }
        let sequence = try #require(sema.symbols.lookup(fqName: [
            "kotlin", "sequences", "Sequence",
        ].map(context.interner.intern)))
        #expect(resultType.classSymbol == sequence)
        #expect(sema.types.nominalTypeParameterVariances(for: resultType.classSymbol) == [.out])
        guard case let .invariant(elementType)? = resultType.args.first else {
            Issue.record("Expected the declared Sequence<T> result for \(functionName)")
            return
        }
        #expect(sema.types.renderType(elementType) == expectedType)
    }
}
#endif
