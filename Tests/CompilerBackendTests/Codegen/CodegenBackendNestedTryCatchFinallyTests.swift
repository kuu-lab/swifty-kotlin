#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendNestedTryCatchFinallyTests {

    @Test
    func testUsePinnedNestedInsideTryCatchDoesNotSkipExceptionRouting() throws {
        let source = """
        import kotlinx.cinterop.ExperimentalForeignApi
        import kotlinx.cinterop.Pinned
        import kotlinx.cinterop.usePinned

        class Box(var value: Int)

        @ExperimentalForeignApi
        fun main() {
            try {
                val box = Box(42)
                box.usePinned { pinned: Pinned<Box> ->
                    println("pinned:${pinned.get().value}")
                    val any: Any = pinned.get().value
                    val s = any as String
                    println(s)
                }
            } catch (e: ClassCastException) {
                println("caught")
            }
            println("done")
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "UsePinnedNestedInsideTryCatchRoutesException",
            expected: "pinned:42\ncaught\ndone\n"
        )
    }
}
#endif
