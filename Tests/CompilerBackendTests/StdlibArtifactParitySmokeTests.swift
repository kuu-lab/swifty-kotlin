@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct StdlibArtifactParitySmokeTests {
    @Test
    func artifactImportsGenericInlineExtensionsDefaultsAndAnnotations() throws {
        let artifactPath = try testStdlibArtifactPath()
        let artifact = URL(fileURLWithPath: artifactPath)
        let records = MetadataDecoder().decode(try Data(
            contentsOf: artifact.appendingPathComponent("metadata.bin")
        ))
        let mapRecords = records.filter { $0.fqName == "kotlin.collections.map" }
        let genericInlineMap = try #require(mapRecords.first {
            $0.isInline && $0.callableTypeParameterSignatures.count >= 2
        })
        let joinRecords = records.filter { $0.fqName == "kotlin.collections.joinToString" }
        #expect(joinRecords.count > 1)
        #expect(joinRecords.contains { $0.valueParameterHasDefaultValues.contains(true) })
        let build = try #require(records.first { $0.fqName == "kotlin.collections.ArrayList.build" })
        #expect(build.annotations.contains { $0.annotationFQName == "kotlin.PublishedApi" })
        let inlineBodyName = MetadataEncoder.inlineKIRFileName(for: genericInlineMap.mangledName)
        let inlineBody = try Data(contentsOf: artifact
            .appendingPathComponent("inline-kir")
            .appendingPathComponent(inlineBodyName))
        #expect(!inlineBody.isEmpty)

        try assertKotlinExecutableOutput(
            """
            fun main() {
                val doubled: List<Int> = listOf(1, 2).map { it * 2 }
                println(doubled.joinToString())
                println(arrayOf("a", "b").joinToString("-"))
            }
            """,
            moduleName: "StdlibMetadataBoundary",
            expected: "2, 4\na-b\n",
            expectEmptyStderr: true,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test(arguments: [false, true])
    func testCollectionEqualityAcrossSourceAndFreshLibrary(useArtifact: Bool) throws {
        let artifactPath = useArtifact ? try StdlibArtifactRegressionTests.buildStdlibArtifact() : nil
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = repoRoot.appendingPathComponent("Tests/SharedFixtures/Kotlin/collection_equality.kt")
        try assertKotlinExecutableOutput(
            inputPath: fixture.path,
            moduleName: "CollectionEquality",
            expected: "OK\n",
            includeStdlib: !useArtifact,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            prepareTestStdlibCache: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test
    func testBigIntegerCompareToAndPriorityQueueAcrossStdlibSurfaces() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let caseBase = repoRoot.appendingPathComponent("Tests/SharedFixtures/Kotlin/big_integer_compare_to")
        let source = caseBase.appendingPathExtension("kt").path
        let expected = try String(
            contentsOf: caseBase.appendingPathExtension("expected"), encoding: .utf8
        )
        let artifactPath = try StdlibArtifactRegressionTests.buildStdlibArtifact()

        for (_, libraryPath) in [("source", nil), ("artifact", artifactPath)] {
            try assertKotlinExecutableOutput(
                inputPath: source,
                moduleName: "KUU2822BigIntegerCompareTo",
                expected: expected,
                expectEmptyStderr: true,
                optLevel: .O0,
                stdlibLibraryPath: libraryPath,
                allowDefaultStdlibLibrary: false,
                requireNoDiagnosticErrors: true
            )
        }
    }

    @Test(arguments: [(true, 0), (true, 2), (false, 0)])
    func testBigDecimalArithmeticAcrossStdlibSurfaces(useArtifact: Bool, optLevelRawValue: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optLevelRawValue))
        let artifactPath = useArtifact ? try StdlibArtifactRegressionTests.buildStdlibArtifact() : nil
        let source = try CompilerTestSupport.diffCaseSource("big_decimal_arithmetic.kt")
        let expected = try CompilerTestSupport.repositoryFileSource(
            "Tests/SharedFixtures/Kotlin/big_decimal_arithmetic.expected"
        )

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU3061_BigDecimalArithmetic_\(optLevel.rawValue)",
            expected: expected,
            expectEmptyStderr: true,
            optLevel: optLevel,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }

    @Test(arguments: [true, false])
    func testKUU2840InlineFinallyExceptionsSkipExitedTryHandlers(allowDefaultStdlibLibrary: Bool) throws {
        let source = try CompilerTestSupport.diffCaseSource("kuu2840_exception_thrown_in_finally.kt")
        try assertKotlinOutput(
            source,
            moduleName: "KUU2840FinallyExceptionRouting",
            expected: "break finally\ncontinue finally\nreturn finally\nouter finally outer-catch\n",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [false, true])
    func coroutineNameRetainsItsContextType(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try CompilerTestSupport.diffCaseSource("coroutine_name_erased_type.kt", file: #filePath),
            expectedOutput: "true\ntrue\ntrue\nfalse\nfirst\nfirst\nnull\nfirst\ntrue\n",
            moduleName: "CoroutineNameType",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }

    @Test(arguments: [false, true])
    func nullableCharArrayConcatPassesItsReceiver(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try CompilerTestSupport.diffCaseSource("chararray_concat_to_string_safe_call.kt", file: #filePath),
            expectedOutput: "hi\nnull\nok\ncustom\nnull\nx\n1\n",
            moduleName: "NullableCharArrayConcat",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }

    @Test func testCodegenGenericArrayJoinToStringAndJoinToUseArrayView() throws {
        let source = """
        fun main() {
            println(arrayOf(1, 2).joinToString())
            println(arrayOf("a", "b").joinToString("-"))

            val buffer = StringBuilder()
            arrayOf(1, 2).joinTo(buffer, ", ")
            println(buffer.toString())
        }
        """
        let expected = "1, 2\na-b\n1, 2\n"

        try assertKotlinOutput(
            source,
            moduleName: "GenericArrayJoinToStringAndJoinTo",
            expected: expected
        )
        try assertKotlinOutput(
            source,
            moduleName: "GenericArrayJoinToStringAndJoinToSourceStdlib",
            expected: expected,
            allowDefaultStdlibLibrary: false
        )
    }

    @Test(arguments: [true, false])
    func testProduceRetainsCapturedFlow(useArtifact: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.*
            import kotlinx.coroutines.channels.*
            import kotlinx.coroutines.flow.*

            fun main() = runBlocking {
                val source = flowOf(4)
                val channel = produce<Int> { source.collect { send(it) } }
                println(channel.receive())
            }
            """,
            expectedOutput: "4\n",
            allowDefaultStdlibLibrary: useArtifact
        )
    }

    @Test(arguments: [true, false])
    func kClassModalityAndSingletons(fromArtifact: Bool) throws {
        try compileAndRunKotlin(
            try CompilerTestSupport.diffCaseSource("kclass_modality_and_singletons.kt", file: #filePath),
            expectedOutput: "2\ntrue\ntrue\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\nfalse\ntrue\n0\ntrue\n1\ntrue\ntrue\n42\ntrue\ntrue\n7\n0\n2\ntrue\ntrue\nfalse\n2\n0\ntrue\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\nfalse\nfalse\n",
            moduleName: "KUU1315KClassModality",
            allowDefaultStdlibLibrary: fromArtifact
        )
    }

    @Test(arguments: [false, true])
    func erasedGenericValueDestinations(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try CompilerTestSupport.diffCaseSource("erased_generic_value_boundaries.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: """
            marker
            direct-any:true
            direct-arg:true
            direct-parent:true
            direct-parent-arg:true
            direct-generic:true
            wrong-string:CCE
            nonnull-any:true
            typed-int:CCE
            return-any:true
            return-block:true
            return-parent:true
            return-target:CCE
            assign-local:true
            assign-property:true
            generic-write:ok
            generic-read:CCE
            branch-any:CCE
            branch-block:CCE
            lambda-any:true
            lambda-branch:CCE
            lambda-inferred:CCE
            lambda-generic:CCE
            named-char:n
            trailing-char:t
            named-value-class:v
            trailing-value-class:w
            lambda-typed:CCE
            null-any:true
            null-int:true
            valid-int:42

            """,
            moduleName: "ErasedGenericValueDestinations",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

    @Test(arguments: [true, false])
    func testCodegenRegexReplaceLambdaPassesMatchResult(useArtifact: Bool) throws {
        let source = """
        fun main() {
            println(Regex("a").replace("aaa") { "X" })
            println(Regex("a").replace("aaa") { it.value + "!" })
            val regex = Regex("(\\\\d+)-(\\\\d+)")
            println(regex.replace("1-2 3-4") { it.groupValues[1] + "+" + it.groupValues[2] })
            println(regex.replace("1-2 3-4") { "X" })
            println(Regex("\\\\w+").replace("hello world") { it.value.uppercase() })
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "RegexReplaceLambda",
            expected: "XXX\na!a!a!\n1+2 3+4\nX X\nHELLO WORLD\n",
            allowDefaultStdlibLibrary: useArtifact
        )
    }

    @Test(arguments: [true, false])
    func sameOverloadedFunctionReferenceComparesEqual(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            try CompilerTestSupport.diffCaseSource("callable_reference_equality_overload.kt", file: #filePath),
            expectedOutput: "true\ntrue\nfalse\n",
            moduleName: "KUU2101CallableReferenceEquality",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
