#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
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
    @Test(arguments: [0, 2])
    func primitiveCallbackCheckcastUnboxesArguments(optimization: Int) throws {
        let source = try diffCaseSource("primitive_callback_after_cast.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "T,F\n098f\n-1,2\n2,3\n1.5,-0.0\nnull,-1,1\n098f6bcd4621d373cade4e832627b4f6\nwrong type\n",
            moduleName: "PrimitiveCallbackAfterCast",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

#endif
