#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct DefinitelyNonNullIntegerLiteralTests {
    @Test
    func nullableTypeArgumentProvidesByteLiteralContextForDefinitelyNonNullParameter() throws {
        let ctx = try semaContext(from: """
        fun <T : Any?> accept(value: T & Any): T & Any = value
        fun accepted(): Byte = accept<Byte?>(127)
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
    }

    @Test
    func nullableTypeArgumentDoesNotAllowNullForDefinitelyNonNullParameter() throws {
        _ = try semaContext(
            from: """
            fun <T : Any?> accept(value: T & Any): T & Any = value
            fun rejected(): Byte = accept<Byte?>(null)
            """,
            expecting: [.error("KSWIFTK-SEMA-0473", containing: "Argument type mismatch.")],
            includeStdlib: false
        )
    }
}
#endif
