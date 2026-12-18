@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func listBuilderKeepsMutableTypeAndFreezes() throws {
        let source = try diffCaseSource("list_builder_erased_receiver.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "[1, 2]\ntrue\nfalse\ntrue\nfrozen\n[1, 2]\n",
            moduleName: "ListBuilderErasedReceiver",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
