#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func channelCloseCallbacksPreserveCallableClosureABI() throws {
        try compileAndRunKotlin(
            try diffCaseSource("coroutine_channel_close_callbacks.kt", file: #filePath),
            expectedOutput: "stored:true\nfirst:true\nsecond:false\nstored-calls:2\n"
                + "literal:true\nliteral-calls:3\nreference:true\nlate:true\n",
            moduleName: "ChannelCloseCallableClosureABI",
            allowDefaultStdlibLibrary: false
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

#endif
