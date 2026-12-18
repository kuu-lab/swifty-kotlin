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
