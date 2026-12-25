@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StringLexicalScopeTests {
    @Test
    func filePrivateTextExtensionRequiresItsDeclaringFile() throws {
        let owner = """
        package kotlin.text
        private fun String.sourceFileMarker(value: Int): Int = value
        fun inOwnFile(s: String): Int = s.sourceFileMarker(1)
        """
        let reader = """
        package lexical.client
        fun inDifferentFile(s: String): Int = s.sourceFileMarker(1)
        """
        try withTemporaryFiles(contents: [owner, reader]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try? runSema(ctx)
            let ownerErrors = diagnosticsForPath(paths[0], in: ctx).filter { $0.severity == .error }
            let readerErrors = diagnosticsForPath(paths[1], in: ctx).filter { $0.severity == .error }
            #expect(ownerErrors.isEmpty)
            #expect(readerErrors.count == 1)
            #expect(readerErrors.contains {
                $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("sourceFileMarker")
            })
        }
    }
}
