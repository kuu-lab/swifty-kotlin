#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendSafeCallLambdaArgumentTests {

    @Test
    func nullablePrimitiveSafeCallLambdaArgumentsAreUnboxed() throws {
        let source = """
        fun implicit(idx: Int?): Char? = idx?.let { "abcd".get(it) }
        fun explicit(idx: Int?): Char? = idx?.let { index -> "abcd".get(index) }
        fun also(idx: Int?) = idx?.also { "abcd".get(it) }

        fun main() {
            println(implicit(2))
            println(explicit(2))
            println(also(2))
            println(implicit(null))
            println(explicit(null))
            println(also(null))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SafeCallLambdaPrimitiveArgument",
            expected: "c\nc\n2\nnull\nnull\nnull\n"
        )
    }
}

@Suite
struct CodegenBackendSecondaryConstructorBackingFieldTests {
    @Test
    func testSecondaryConstructorBackingFieldInKklibO0() throws {
        try assertKotlinOutput(
            try source(),
            moduleName: "SecondaryConstructorBackingFieldKklibO0",
            expected: "OK\nAK|BK|OK|OK|O|OSK|OSK|OK\n",
            optLevel: .O0,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test
    func testSecondaryConstructorBackingFieldInKklibO2() throws {
        try assertKotlinOutput(
            try source(),
            moduleName: "SecondaryConstructorBackingFieldKklibO2",
            expected: "OK\nAK|BK|OK|OK|O|OSK|OSK|OK\n",
            optLevel: .O2,
            allowDefaultStdlibLibrary: true
        )
    }

    private func source() throws -> String {
        let repositoryRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let sourceURL = repositoryRoot.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/kuu_2385_secondary_constructor_custom_getter_backing_field.kt"
        )
        return try String(contentsOf: sourceURL, encoding: .utf8)
    }
}

@Suite
struct CodegenBackendSequenceChunkedWindowedTransformRegressionTests {

    @Test
    func testCodegenSequenceChunkedWindowedTransformRegression() throws {
        let source = try diffCaseSource("sequence_chunked_windowed_transform.kt")

        try assertKotlinOutput(
            source,
            moduleName: "SequenceChunkedWindowedTransformRegression",
            expected:
                """
                [3, 7, 5]
                [6, 9, 12]
                [6, 9, 12]
                [3, 7]
                [103, 107, 105]
                [106, 109, 112]
                [106, 109, 112]
                []
                []
                chunked(0) transform: size 0 must be greater than zero.
                windowed(0) transform: Both size 0 and step 1 must be greater than zero.
                """
                + "\n"
        )
    }
}
#endif
