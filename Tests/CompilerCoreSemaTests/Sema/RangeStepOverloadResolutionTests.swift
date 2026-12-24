@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeStepOverloadResolutionTests {
    private let declarations = """
    package kotlin.ranges
    open class IntProgression { val step: Int = 2 }
    class IntRange : IntProgression()
    infix fun IntRange.step(step: Int): IntProgression = IntProgression()
    """

    @Test
    func preservesStepPropertySafeCallsAndVisibleUserOverloads() throws {
        let context = try semaContext(from: [
            declarations,
            """
            private fun IntRange.step(marker: String): String = marker
            fun typed(range: IntRange): IntProgression = range.step(step = 2)
            fun safe(range: IntRange?): IntProgression? = range?.step(step = 2)
            fun property(range: IntProgression): Int = range.step
            fun scoped(): String = (1..4).step(marker = "local")
            """,
        ])
        #expect(context.errorDiagnostics.isEmpty)
    }

    @Test
    func rejectsWrongLabelForStepOnRangeLiteral() throws {
        _ = try semaContext(from: [
            declarations,
            """
            fun invalid() = (1..4).step(other = 2)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002")])
    }
}
