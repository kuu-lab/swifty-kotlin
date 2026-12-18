@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OnlyInputTypesLeanTests {

    private static let annotation = """
    package kotlin.internal
    annotation class OnlyInputTypes
    """

    @Test
    func rejectsCommonSupertypeInferredFromDifferentInputs() throws {
        let ctx = try semaContext(from: [Self.annotation, """
        import kotlin.internal.OnlyInputTypes

        open class Parent
        class Left : Parent()
        class Right : Parent()

        fun <T> unrestricted(a: T, b: T) {}
        fun <@OnlyInputTypes T> restricted(a: T, b: T) {}

        fun test(left: Left, right: Right) {
            unrestricted(left, right)
            restricted(left, right)
        }
        """], expecting: [.error("KSWIFTK-SEMA-0002", containing: "No viable overload")], includeStdlib: false)
        let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
        #expect(ctx.sourceManager.lineColumn(of: range.start).line == 12)
    }

    @Test
    func acceptsAnExplicitlyTypedNullableAnyInput() throws {
        _ = try semaContext(from: [Self.annotation, """
        import kotlin.internal.OnlyInputTypes

        fun <@OnlyInputTypes T> restricted(a: T, b: T) {}

        fun test(known: String, erased: Any?) {
            restricted(known, erased)
            restricted(erased, known)
        }
        """], includeStdlib: false)
    }
}
