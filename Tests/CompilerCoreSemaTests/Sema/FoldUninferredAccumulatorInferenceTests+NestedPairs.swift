#if canImport(Testing)
import Testing
@testable import CompilerTestSupport

extension FoldUninferredAccumulatorInferenceTests {
    @Test func nestedToCallsPreserveFoldAccumulatorAndLambdaParameterOrder() throws {
        _ = try semaContext(from: """
        fun grouped(words: List<String>): Map<Int, Pair<String, Pair<Int, Int>>> =
            words.fold(emptyMap()) { acc, word ->
                acc + (word.length to (word to (word.length to acc.size)))
            }

        fun updated(values: List<Int>): Pair<String, Pair<Int, Int>> =
            values.foldRightIndexed("seed" to (0 to 0)) { index, value, acc ->
                acc.first to ((acc.second.first + value) to index)
            }
        """, includeStdlib: true)
    }
}
#endif
