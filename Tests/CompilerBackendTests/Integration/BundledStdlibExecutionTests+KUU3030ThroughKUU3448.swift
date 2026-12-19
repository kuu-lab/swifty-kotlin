#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func testGenericDelegateFactoryOnObjectExtensionProperty(
        useArtifact: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        if useArtifact { TestStdlibCache.shared.prepare() }
        try compileAndRunKotlin(
            """
            class D<E, R> {
                operator fun getValue(recv: E, p: Any?): R = "OK" as R
            }
            fun <E, R> mk(): D<E, R> = D()
            object H {
                val Int.s: String by mk()
                fun check(): String = with(this) { 1.s }
            }
            fun main() {
                println(H.check())
            }
            """,
            expectedOutput: "OK\n",
            moduleName: "KUU3030GenericDelegateObjectExtensionProperty",
            allowDefaultStdlibLibrary: useArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: "",
            requireNoCompilerDiagnostics: useArtifact
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testCustomRangeToReturningNonStdlibIntRangeSupportsMembership() throws {
        try compileAndRunKotlin(
            try diffCaseSource("custom_range_named_int_range.kt", file: #filePath),
            expectedOutput: "true\nfalse\ntrue\ntrue\nfalse\ntrue\ntrue\n",
            moduleName: "KUU3178CustomRangeToMembership",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testKuu3439NullableValueClassPayloadFromGenericLambda() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3439_nullable_any_generic_lambda_null.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU3439NullableValueClassPayloadFromGenericLambda",
            allowDefaultStdlibLibrary: false,
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testKUU3448ArrayHOFCompleteness() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3448_array_hof.kt", file: #filePath),
            expectedOutput: "KUU-3448 array HOFs passed\n",
            moduleName: "KUU3448ArrayHOFCompleteness",
            allowDefaultStdlibLibrary: false
        )
    }
}
#endif
