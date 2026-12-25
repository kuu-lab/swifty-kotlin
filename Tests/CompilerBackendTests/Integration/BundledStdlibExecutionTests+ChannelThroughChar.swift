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
}

extension BundledStdlibExecutionTests {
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

#endif
