@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct NestedBlockLocalFunctionExecutionTests {
    @Test
    func upstreamAndNestedBlockCasesExecute() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            diffCaseSource("kuu_2247_nested_block_local_functions.kt", file: #filePath),
            expectedOutput: "OK\nOK\nOK\nwhile\nfor\nlambda\ninnerouter\n",
            moduleName: "KUU2247NestedBlockLocalFunctions",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}
