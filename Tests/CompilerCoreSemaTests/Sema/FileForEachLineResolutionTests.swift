@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FileForEachLineResolutionTests {
    @Test func resolvesSafeCallsAndAliasedSourceExtension() throws {
        let ctx = try semaContext(from: """
        import java.io.File
        import kotlin.io.forEachLine as visitLines
        import kotlin.io.forEachLine

        fun visit(file: File?, action: (String) -> Unit): Unit? =
            file?.forEachLine(action = action)

        fun visitAlias(file: File, action: (String) -> Unit) =
            file.visitLines(action)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func rejectsUnknownActionLabel() throws {
        _ = try semaContext(from: """
        import java.io.File

        fun invalid(file: File, action: (String) -> Unit) {
            file.forEachLine(notAction = action)
        }
        """, expecting: [.error("KSWIFTK-SEMA-0002")],
            includeStdlib: true, allowDefaultStdlibLibrary: true)
    }
}
