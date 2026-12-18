#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func constructorReflectionPreservesPackedVarargArrays(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            try diffCaseSource("reflection_constructor_vararg_arrays.kt", file: #filePath),
            expectedOutput: "2\n2\nkotlin.Array<out kotlin.String>\ntrue\n2\n2\n"
                + "kotlin.IntArray\n2\n5\nkotlin.DoubleArray\n2\n4.0\n",
            moduleName: "ConstructorPackedVarargArrays",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [true, false])
    func channelCloseCallbacksPreserveCallableClosureABI(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            try diffCaseSource("coroutine_channel_close_callbacks.kt", file: #filePath),
            expectedOutput: "stored:true\nfirst:true\nsecond:false\nstored-calls:2\n"
                + "literal:true\nliteral-calls:3\nreference:true\nlate:true\n",
            moduleName: "ChannelCloseCallableClosureABI",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testIntArrayScanIndexedFromSource() throws {
        try compileAndRunKotlin(
            try diffCaseSource("primitive_array_scan_indexed.kt", file: #filePath),
            expectedOutput: """
            1, 1, 2, 4
            0, 0, 1, 1
            1, 2, 2, 2
            7
            seed;seed|0:4;seed|0:4|1:-1;seed|0:4|1:-1|2:3
            """ + "\n",
            moduleName: "KUU1890IntArrayScanIndexedSource",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func primitiveCallbackCheckcastUnboxesArguments(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("primitive_callback_after_cast.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "T,F\n098f\n-1,2\n2,3\n1.5,-0.0\nnull,-1,1\n098f6bcd4621d373cade4e832627b4f6\nwrong type\n",
            moduleName: "PrimitiveCallbackAfterCast",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func primitiveStreamsAreSingleUse(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("primitive_long_double_stream_single_use.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "long-before=0\nlong-parent=rejected\nlong-first=2\nlong-calls=2\nlong-child=rejected\ndouble-parent=rejected\nboxed-count=2\nboxed-reuse=rejected\nlong-sum=3\nlong-reuse=rejected\ndouble-before=0\ndouble-first=1.0\ndouble-calls=1\ndouble-reuse=rejected\nempty-present=false\nempty-reuse=rejected\nlong-limit=rejected\nlong-after-limit=4\ndouble-skip=rejected\ndouble-after-skip=4.5\n",
            moduleName: "PrimitiveStreamSingleUse",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testPrintlnCharArrayPrintsContents() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val r = CharArray(10) { 'x' }
                r[3] = '#'
                println(r)
                print(r)
                println()
                println(charArrayOf('a', 'b', 'c'))
                println(CharArray(0) { 'x' })
            }
            """,
            expectedOutput: "xxx#xxxxxx\nxxx#xxxxxx\nabc\n\n",
            moduleName: "PrintlnCharArray"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func qualifiedPrimitiveCallableReference(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optimizationLevel = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("qualified_primitive_callable_reference.kt", file: #filePath),
            expectedOutput: "OK\nor\n6\nfalse\n6\n",
            moduleName: "KUU4137QualifiedPrimitiveCallableReference",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            optLevel: optimizationLevel == 0 ? .O0 : .O2
        )
    }
}
#endif
