#if canImport(Testing)
@testable import CompilerCore
import Testing
import TestStdlibCache

@Suite
struct AtomicLongArrayArithmeticSourceTests {
    @Test(arguments: [false, true])
    func nominalLongAdditionsKeepWraparoundBoundsAndAliases(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let source = """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicLongArray
            import kotlin.concurrent.atomics.fetchAndAddAt as explicitFetch
            import kotlin.concurrent.atomics.addAndFetchAt as explicitAdd

            fun main() {
                val array = AtomicLongArray(longArrayOf(Long.MAX_VALUE, 0L))
                println(array.fetchAndAddAt(delta = 1L, index = 0))
                println(array.addAndFetchAt(delta = -1L, index = 0))
                println(array.explicitFetch(1, -7L))
                println(array.explicitAdd(1, 5L))
                try {
                    println(array.fetchAndAddAt(-1, 1L))
                } catch (e: IndexOutOfBoundsException) {
                    println("fetch lower bound")
                }
                try {
                    println(array.addAndFetchAt(array.size, 1L))
                } catch (e: IndexOutOfBoundsException) {
                    println("add upper bound")
                }
                try {
                    println(array.explicitFetch(array.size, 1L))
                } catch (e: IndexOutOfBoundsException) {
                    println("alias fetch upper bound")
                }
                try {
                    println(array.explicitAdd(-1, 1L))
                } catch (e: IndexOutOfBoundsException) {
                    println("alias add lower bound")
                }
                println(array)
            }
            """
        try compileAndRunKotlin(
            source, expectedOutput: """
                9223372036854775807
                9223372036854775807
                0
                -2
                fetch lower bound
                add upper bound
                alias fetch upper bound
                alias add lower bound
                [9223372036854775807, -2]

                """,
            moduleName: "AtomicLongArrayArithmeticSource",
            allowDefaultStdlibLibrary: useArtifact,
            expectedStderr: ""
        )
    }
}
#endif
