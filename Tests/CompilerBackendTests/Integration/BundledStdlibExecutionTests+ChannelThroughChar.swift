#if canImport(Testing)
@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testChannelInterfaceDelegationExecution() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kotlinx_coroutines_channel_interface_delegation.kt", file: #filePath),
            expectedOutput: """
            41
            1
            false
            true
            true
            true
            """ + "\n",
            moduleName: "ChannelInterfaceDelegation",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testCharArrayConstructorsExecuteWithExpectedContents() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val sized = CharArray(3)
                println(sized.size)
                println(sized[0].code)

                val initialized = CharArray(3) { Char(it + 65) }
                println(initialized[0])
                println(initialized[2])
                println(CharArray(0) { 'x' }.size)
            }
            """,
            expectedOutput: "3\n0\nA\nC\n0\n",
            moduleName: "CharArrayConstructors"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func nullableCharArrayConcatPassesItsReceiver(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("chararray_concat_to_string_safe_call.kt", file: #filePath),
            expectedOutput: "hi\nnull\nok\ncustom\nnull\nx\n1\n",
            moduleName: "NullableCharArrayConcat",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testCharArraySumOfIntExecution() throws {
        try compileAndRunKotlin(
            try diffCaseSource("chararray_sumof_int.kt", file: #filePath),
            expectedOutput: "4\n0\n0\n-6\n155\n3\n67,65,66\n-2147483648\n177724\n4\n4\n3\n4\n4\n4\n4\n",
            moduleName: "KUU2002CharArraySumOfInt",
            allowDefaultStdlibLibrary: false,
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func charSequenceStreamsRemainLazy(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("charsequence_streams_lazy.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "chars=65,55357,56832,66\npoints=65,128512,66\nempty=\nunpaired=88,55296,89,56320\nlate-map=133\nlate-boxed=2\nlate-custom=131\ncalls-before=0\nfirst=65\ncalls-after=1\nlate-long=133\nonce=1\nreuse=rejected\n",
            moduleName: "CharSequenceStreams",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
#endif
