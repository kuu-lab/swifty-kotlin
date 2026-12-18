@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ConflictingClassUpperBoundsTests {

    @Test
    func reportsTheFirstIncomparablePairInDeclarationOrder() throws {
        let ctx = try semaContext(
            from: """
            interface Marker
            open class Base
            class Derived : Base()
            class Unrelated
            class Later

            fun <T> validate(value: T): T
                where T : Base, T : Marker, T : Derived, T : Unrelated, T : Later = value
            """,
            expecting: [.error("KSWIFTK-SEMA-0305", containing: "'Base' and 'Unrelated'")],
            includeStdlib: false
        )

        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0305", severity: .error).count == 1)
    }
}
