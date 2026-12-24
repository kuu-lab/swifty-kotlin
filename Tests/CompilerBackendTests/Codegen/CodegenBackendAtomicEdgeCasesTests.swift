#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendAtomicEdgeCasesTests {

    @Test
    func testAtomicIntToStringWithErasedReceiverAndLegacyAlias() throws {
        try assertKotlinOutput(
            """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicInt
            import kotlin.concurrent.atomics.toString as legacyToString

            fun stringify(value: Any): String = value.toString()

            fun main() {
                val count = AtomicInt(-17)
                val erased: Any = count
                println(count.toString())
                println(stringify(erased))
                println("$erased")
                println(count.legacyToString())
                count.store(newValue = Int.MIN_VALUE)
                println(count.toString())
                println(stringify(erased))
                println("$erased")
                println(count.legacyToString())
            }
            """,
            moduleName: "AtomicIntToString",
            expected: "-17\n-17\n-17\n-17\n-2147483648\n-2147483648\n-2147483648\n-2147483648\n"
        )
    }
}
#endif
