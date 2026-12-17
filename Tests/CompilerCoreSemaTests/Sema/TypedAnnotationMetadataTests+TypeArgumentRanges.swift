@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypedAnnotationMetadataTests {

    @Test
    func typePositionAnnotationTypeArgumentsAreValidatedWithNestedCommasAndProjections() throws {
        _ = try semaContext(from: """
        annotation class Pair<T, U>
        fun split(x: @Pair<Pair<Int, String>, (Int, String) -> Int,> Int): Int = x
        fun projections(x: @Pair<*, out String> Int): Int = x
        """, includeStdlib: false)
    }
}
