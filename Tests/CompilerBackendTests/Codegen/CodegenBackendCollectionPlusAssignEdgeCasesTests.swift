@testable import CompilerCore
import Foundation
#if canImport(Testing)
import Testing


@Suite
struct CodegenBackendCollectionPlusAssignEdgeCasesTests {

    @Test
    func testCompoundAssignmentUsesRuntimeCollectionBridges() throws {
        let source = """
        class Registry {
            companion object {
                val list: MutableList<Int> = mutableListOf(1)
                val set: MutableSet<Int> = mutableSetOf(1)
                val booleans: MutableList<Boolean> = mutableListOf()
                init {
                    list += 2
                    list += listOf(3)
                    list -= 1
                    list -= listOf(2)
                    set += 2
                    set += listOf(3)
                    set -= 1
                    set -= listOf(2)
                    booleans += true
                }
            }
        }

        fun main() {
            val list: MutableList<Int> = mutableListOf(1)
            list += 2
            list += listOf(3)
            list -= 1
            list -= listOf(2)
            println(list)

            val set: MutableSet<Int> = mutableSetOf(1)
            set += 2
            set += listOf(3)
            set -= 1
            set -= listOf(2)
            println(set)

            val booleans: MutableList<Boolean> = mutableListOf()
            booleans += true
            println(Registry.list)
            println(Registry.set)
            println(Registry.booleans)
            println(booleans)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "RuntimeCollectionCompoundAssign",
            expected: "[3]\n[3]\n[3]\n[3]\n[true]\n[true]\n",
            allowDefaultStdlibLibrary: true
        )
    }

}
#endif
