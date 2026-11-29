#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func groupingReduceToUpdatesExistingValuesAndReturnsDestination(mode: EmitMode) throws {
        try withWorkspace { root in
            try runRuntimeParity("""
            fun reduceUntilStop(values: List<String>): String {
                values.groupingBy { it.length }.reduceTo(mutableMapOf<Int, String>()) { _, accumulator, element ->
                    if (element == "no") return "stopped"
                    "$accumulator/$element"
                }
                return "completed"
            }

            fun main() {
                val grouping = listOf("apple", "apricot", "banana").groupingBy { it.substring(0, 1) }
                val destination = mutableMapOf("a" to "seed", "z" to "stay")
                val result = grouping.reduceTo(destination) { _, accumulator, element -> "$accumulator/$element" }
                println(result)
                println(result === destination)
                println(emptyList<String>().groupingBy { it }.reduceTo(destination) { _, accumulator, element ->
                    "$accumulator/$element"
                })
                val nullableDestination: MutableMap<String, String?> = mutableMapOf("a" to null)
                var sawRegisteredNull = false
                val nullableResult = grouping.reduceTo(nullableDestination) { _, accumulator, element ->
                    if (accumulator == null) sawRegisteredNull = true
                    "${accumulator ?: "null"}/$element"
                }
                println(sawRegisteredNull)
                println(nullableResult)
                println(reduceUntilStop(listOf("go", "no")))
                println(reduceUntilStop(listOf("go", "yo")))
            }
            """, expected: "{a=seed/apple/apricot, z=stay, b=banana}\ntrue\n{a=seed/apple/apricot, z=stay, b=banana}\ntrue\n{a=null/apple/apricot, b=banana}\nstopped\ncompleted\n", mode: mode, root: root)
        }
    }
}
#endif
