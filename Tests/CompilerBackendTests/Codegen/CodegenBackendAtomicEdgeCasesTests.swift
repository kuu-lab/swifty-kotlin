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
            import kotlin.concurrent.AtomicBoolean
            import kotlin.concurrent.toString as boolRender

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

                val flag = AtomicBoolean(false)
                println(flag.toString())
                println(flag.boolRender())
                println(stringify(flag))
                println("$flag")
                flag.store(true)
                println(flag.toString())
                println(flag.boolRender())
                println(stringify(flag))
                println("$flag")
                flag.value = false
                println(flag.toString())
                println(flag.boolRender())
                println(stringify(flag))
                println("$flag")
            }
            """,
            moduleName: "AtomicIntToString",
            expected: "-17\n-17\n-17\n-17\n-2147483648\n-2147483648\n-2147483648\n-2147483648\n"
                + "false\nfalse\nfalse\nfalse\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\nfalse\nfalse\n"
        )
    }
}
#endif
