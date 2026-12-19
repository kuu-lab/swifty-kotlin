#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendTakeIfTakeUnlessTests {

    @Test
    func testCodegenStringTakeIfTakeUnless() throws {
        let source = """
        fun main() {
            // takeIf: returns receiver String if predicate is true, else null
            println("hello".takeIf { it.isNotEmpty() })   // hello
            println("".takeIf { it.isNotEmpty() })        // null
            println("kotlin".takeIf { it.length > 3 })   // kotlin
            println("hi".takeIf { it.length > 5 })       // null

            // takeUnless: returns receiver String if predicate is false, else null
            println("hello".takeUnless { it.isEmpty() })  // hello
            println("".takeUnless { it.isEmpty() })       // null
            println("kotlin".takeUnless { it.length > 10 })  // kotlin
            println("hello world".takeUnless { it.length > 5 })  // null
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "StringTakeIfTakeUnless",
            expected: "hello\nnull\nkotlin\nnull\nhello\nnull\nkotlin\nnull\n"
        )
    }
}

@Suite
struct CodegenBackendTypeParameterNullCastTests {
    @Test
    func definitelyNotNullArgumentMakesGenericNullCastThrow() throws {
        let source = """
        interface Param<T : Any> { val isNullable: Boolean }
        object IntParam : Param<Int> { override val isNullable get() = true }
        fun <T> queryParam(param: Param<T & Any>): T {
            if (param.isNullable) return null as T
            return null as T
        }
        fun main() {
            try {
                queryParam(IntParam)
            } catch (e: Throwable) {
                return
            }
            throw null as Throwable
        }
        """

        try withTemporaryFile(contents: source) { inputPath in
            let outputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: outputPath) }

            let options = CompilerOptions(
                moduleName: "DefinitelyNotNullGenericNullCast",
                inputs: [inputPath],
                outputPath: outputPath,
                emit: .executable,
                target: CompilerTestSupport.defaultTargetTriple(),
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            let compilation = makeTestDriver().runForTesting(options: options)
            try assertCompilationSucceeded(compilation)

            let result = try CommandRunner.run(executable: outputPath, arguments: [])
            #expect(result.exitCode == 0)
        }
    }
}

@Suite
struct CodegenBackendWhenInfixExpressionBodyTests {
    @Test(arguments: [false, true])
    func whenToPairAndFollowingDeclarations(stdlibFromSource: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 4 { root.deleteLastPathComponent() }
        let source = try String(contentsOf: root.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/when_expression_body_infix_to.kt"
        ), encoding: .utf8)
        let artifact = stdlibFromSource ? nil : try testStdlibArtifactPath()
        try assertKotlinExecutableOutput(
            source,
            moduleName: "WhenInfixExpressionBody",
            expected: "(1, 3)\n(1, 3)\n(2, 3)\n(1, 3)\n(2, 3)\n(1, 3)\n(2, 3)\n4\n5\n6\n",
            expectEmptyStderr: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibLibraryPath: artifact,
            allowDefaultStdlibLibrary: false,
            requireNoDiagnosticErrors: true
        )
    }
}
#endif
