@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct LocalFunctionLocalClassChainTests {
    @Test
    func localFunctionForwardsLocalClassCaptures() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            diffCaseSource("kuu_2931_local_function_local_class_chain.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU2931LocalFunctionLocalClassChain",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}
