@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct UnresolvedAnnotationTests {
    @Test
    func unresolvedDeclarationAnnotationIsReported() throws {
        let ctx = try semaContext(from: """
            @NonExistent
            fun f() = 1

            fun main() { println(f()) }
            """, expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], allowDefaultStdlibLibrary: true)

        let unresolvedAnnotations = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0022" && $0.message == "Unresolved reference 'NonExistent'."
        }
        #expect(unresolvedAnnotations.count == 1, "Expected one unresolved annotation diagnostic, got: \(unresolvedAnnotations)")
    }
}
