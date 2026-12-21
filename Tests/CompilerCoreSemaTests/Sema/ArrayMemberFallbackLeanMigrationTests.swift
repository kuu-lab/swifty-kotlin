#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ArrayMemberFallbackLeanMigrationTests {
    @Test
    func copyOfWithMoreThan255ArgumentsIsRejectedAsInvalidArity() {
        let control = makeContext("""
        fun widen(values: IntArray) = values.copyOf(2)
        """)
        #expect(!control.diagnostics.hasError, "\(control.diagnostics.diagnostics)")

        let arguments = Array(repeating: "0", count: 256).joined(separator: ", ")
        let ctx = makeContext("""
        fun widen(values: IntArray) = values.copyOf(\(arguments))
        """)

        #expect(ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    private func makeContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        do {
            try runSema(ctx)
        } catch {
        }
        return ctx
    }
}
#endif
