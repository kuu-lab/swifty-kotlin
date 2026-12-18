@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func linkedListStringUsesPublicCollectionIdentity() throws {
        let source = try diffCaseSource("java_linkedlist_self_string.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "[]\n[null, tail, (this Collection)]\n[null, tail, (this Collection)]\n[null, tail, (this Collection)]\n[[value], other, (this Collection)]\n",
            moduleName: "LinkedListSelfString",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0,
            expectedStderr: ""
        )
    }
}
