#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func nonNullIdentityNullFoldPreservesOperands(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("non_null_identity_null_fold.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "true\ntrue\nfalse\nfalse\n4\ntrue\nfalse\nfalse\ntrue\ntrue\nfalse\n6\n",
            moduleName: "NonNullIdentityNullFold",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test func testImmutableBlobFactoryLinksAndTruncatesVarargs() throws {
        try compileAndRunKotlin(
            """
            @file:Suppress("DEPRECATION_ERROR")

            import kotlin.native.immutableBlobOf

            fun main() {
                val direct = immutableBlobOf(0x41, 0x42)
                println(direct.size)
                println(direct[0])
                val source = shortArrayOf(65, 255, 256, -1)
                val blob = immutableBlobOf(*source)
                println(blob.size)
                println(blob[0])
                println(blob[1])
                println(blob[2])
                println(blob[3])
                val empty = immutableBlobOf()
                println(empty.size)
            }
            """,
            expectedOutput: "2\n65\n4\n65\n-1\n0\n-1\n0\n"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func extensionPrefixIncrementWithDefaultArgument(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3600_extension_prefix_inc_default_arg.kt", file: #filePath),
            expectedOutput: """
            OK
            prefix statement: 12, defaults=1
            prefix value: 14, current=14, defaults=2
            postfix value: 14, current=16, defaults=3
            prefix decrement: 14, current=14, defaults=4
            postfix decrement: 14, current=12, defaults=5

            """,
            moduleName: "KUU3600PrefixIncrementDefaultArgument",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func indexedIntegerArraysWrapAtTheirDeclaredWidth(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optimizationLevel = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("kuu_3096_indexed_integer_array_overflow.kt", file: #filePath)
        if allowDefaultStdlibLibrary {
            TestStdlibCache.shared.prepare()
        }
        try compileAndRunKotlin(
            source,
            expectedOutput: "OK\n",
            moduleName: "KUU3096IndexedIntegerArrayOverflow",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            optLevel: optimizationLevel == 0 ? .O0 : .O2
        )
    }
}
#endif
