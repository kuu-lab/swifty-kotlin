@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testByteStringIndexOfDefaultBridgesDispatch() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kotlinx_io_bytestring_indexof_default_bridges.kt", file: #filePath),
            expectedOutput: "1\n2\n1\n-1\n-1\n0\n0\n",
            moduleName: "KUU2618ByteStringIndexOfDefaultBridges",
            allowDefaultStdlibLibrary: false
        )
    }
}
