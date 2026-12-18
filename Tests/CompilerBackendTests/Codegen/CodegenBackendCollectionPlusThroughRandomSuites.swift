#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendCollectionPlusEdgeCasesTests {

    @Test
    func testCodegenCollectionPlusHandlesListAndMapVariants() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2)
            println(values + 3)
            println(values + listOf(4, 5))

            val map = mapOf("a" to 1)
            val added = map + ("b" to 2)
            val overwritten = added + ("a" to 9)
            println(added)
            println(overwritten)
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionPlusEdgeCases", expected: "[1, 2, 3]\n[1, 2, 4, 5]\n{a=1, b=2}\n{a=9, b=2}\n")
    }

    @Test
    func testCodegenRangeReceiverPlusAndMinusReturnLists() throws {
        let source = """
        fun main() {
            println((1..5).minus(3))
            println((1..5).plus(6))
            println((1..5).minus(listOf(1, 2)))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionPlusMinusRangeReceiver",
            expected: "[1, 2, 4, 5]\n[1, 2, 3, 4, 5, 6]\n[3, 4, 5]\n"
        )
    }
}

@Suite
struct CodegenBackendCollectionPlusElementEdgeCasesTests {

    @Test
    func testCodegenCollectionPlusElementAppendsElementToIterableAsList() throws {
        let source = """
        fun main() {
            println(listOf(1, 2).plusElement(3))
            println(setOf("a", "b").plusElement("c"))
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionPlusElementEdgeCases", expected: "[1, 2, 3]\n[a, b, c]\n")
    }
}

@Suite
struct CodegenBackendCollectionRandomEdgeCasesTests {

    @Test
    func codegenCollectionRandomReadsCollectionReceivers() throws {
        let source = """
        fun main() {
            println(setOf("solo").random())
            val values: Collection<Int> = setOf(7)
            println(values.random())
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionRandomEdgeCases", expected: "solo\n7\n")
    }
}

@Suite(.serialized)
struct CodegenBackendCollectionRandomOrNullEdgeCasesTests {

    @Test
    func testCodegenCollectionRandomOrNullReadsCollectionReceivers() throws {
        let source = """
        fun main() {
            println(setOf("solo").randomOrNull())
            println(emptySet<Int>().randomOrNull() == null)
            val values: Collection<Int> = setOf(7)
            println(values.randomOrNull())
        }
        """

        try assertKotlinOutput(source, moduleName: "CollectionRandomOrNullEdgeCases", expected: "solo\ntrue\n7\n")
    }
}
#endif
