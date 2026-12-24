@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FileForEachBlockCallbackTests {
    @Test func rejectsAListCallbackInsteadOfInventingAMember() throws {
        _ = try semaContext(from: """
        import java.io.File

        fun invalid(file: File) {
            file.forEachBlock { block: List<Int>, valid: Int ->
                println(valid + block.size)
            }
        }
        """, expecting: [.error("KSWIFTK-SEMA-0025", containing: "ByteArray")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}
