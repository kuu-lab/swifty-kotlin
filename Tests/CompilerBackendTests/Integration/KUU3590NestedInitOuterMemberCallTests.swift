@testable import CompilerCore
import TestStdlibCache
import Testing

@Suite(.serialized)
struct KUU3590NestedInitOuterMemberCallTests {
    @Test
    func outerMemberCallFromObjectInitInsideRunPreservesEnclosingReceiver() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            diffCaseSource("kuu_3590_outer_member_call_nested_object_init.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU3590NestedInitOuterMemberCall",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}
