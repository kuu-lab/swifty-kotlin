#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConstructorPropertyActualTests {
    @Test(arguments: [
        "class C(actual val x: Int)",
        "class C(actual var x: Int)",
        "data class C(actual val id: Int, actual var size: Int)",
        "class Outer { class C(actual val x: Int) }",
    ])
    func constructorPropertyActualDoesNotRequireAnExpect(source: String) throws {
        _ = try semaContext(from: source, includeStdlib: false)
    }

    @Test
    func orphanDiagnosticsStayOnOrdinaryPropertiesAfterAConstructorProperty() throws {
        let ctx = try semaContext(
            from: """
            class C(actual val x: Int) {
                actual val body: Int = 1
            }
            actual val top: Int = 1
            """,
            expecting: [.error("KSWIFTK-SEMA-0410", count: 2)],
            includeStdlib: false
        )
        let lines = ctx.errorDiagnostics.compactMap(\.primaryRange).map {
            ctx.sourceManager.lineColumn(of: $0.start).line
        }
        #expect(lines.sorted() == [2, 4])
    }
}
#endif
