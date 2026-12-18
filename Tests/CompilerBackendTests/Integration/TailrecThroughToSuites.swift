#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing

@Suite(.serialized)
struct TailrecVarargSpreadLambdaTests {
    @Test(arguments: [true, false])
    func tailrecVarargSpreadRebindsFunctionParameter(allowDefaultStdlibLibrary: Bool) throws {
        try checkTailrecVarargSpreadRebindsFunctionParameter(
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary, optLevel: TestOptimization.defaultLevel
        )
    }

    func checkTailrecVarargSpreadRebindsFunctionParameter(
        allowDefaultStdlibLibrary: Bool, optLevel: OptimizationLevel
    ) throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            """
            tailrec fun <T> collect(vararg items: String, fn: (String) -> T): T = when (items.size) {
                0 -> fn("")
                else -> collect(*items.drop(1).toTypedArray()) { s -> fn(items.first() + s) }
            }

            tailrec fun firstOnly(vararg items: String, fn: (String) -> String): String = when (items.size) {
                0 -> fn("")
                else -> firstOnly(*items.drop(1).toTypedArray()) { fn(items.first()) }
            }

            tailrec fun nest(n: Int, fn: (String) -> String): String {
                if (n == 0) {
                    return fn("")
                }
                return nest(n - 1) { s -> fn("x" + s) }
            }

            fun main() {
                println(collect("a", "b", "c", "d", "e") { it })
                println(firstOnly("a", "b", "c") { "seed:" + it })
                println(nest(3) { "base:" + it })
            }
            """,
            expectedOutput: "abcde\nseed:a\nbase:xxx\n",
            moduleName: "KUU3222TailrecVarargSpread",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            optLevel: optLevel
        )
    }
}

@Suite(.serialized)
struct ToCollectionRewriteExecutionTests {
    @Test
    func testNativeToCollectionRoutesSourcesAndReturnsDestinationInstance() throws {
        let source = """
        fun main() {
            val listDestination = mutableListOf(0)
            val listResult = listOf(1, 2).toCollection(listDestination)
            println(listResult === listDestination)
            listResult.add(3)
            println(listDestination)

            val setDestination = mutableSetOf(0)
            val setResult = setOf(1, 2).toCollection(setDestination)
            println(setResult === setDestination)
            setResult.add(3)
            println(setDestination.sorted())

            val arrayDestination = mutableListOf(0)
            val arrayResult = arrayOf(1, 2).toCollection(arrayDestination)
            println(arrayResult === arrayDestination)
            arrayResult.add(3)
            println(arrayDestination)

            val sequenceDestination = mutableSetOf(0)
            val sequenceResult = sequenceOf(1, 2).toCollection(sequenceDestination)
            println(sequenceResult === sequenceDestination)
            sequenceResult.add(3)
            println(sequenceDestination.sorted())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ToCollectionRewriteExecution",
            expected: "true\n[0, 1, 2, 3]\ntrue\n[0, 1, 2, 3]\ntrue\n[0, 1, 2, 3]\ntrue\n[0, 1, 2, 3]\n"
        )
    }
}
#endif
