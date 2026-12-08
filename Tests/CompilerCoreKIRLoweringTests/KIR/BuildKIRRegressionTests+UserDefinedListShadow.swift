#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension BuildKIRRegressionTests {
    @Test func testUserDefinedListMemberPropertyAccessDoesNotUseCollectionFallback() throws {
        let ctx = try kirContext(
            from: """
        class List<T>(val head: T, val tail: List<T>? = null)
        fun <T> List<T>.mapHead(f: (T) -> T): List<T> = List<T>(f(head), null)
        fun main() { val head = List<Int>(1).mapHead { it * 2 }.head }
        """,
            includeStdlib: false
        )
    }
}
#endif
