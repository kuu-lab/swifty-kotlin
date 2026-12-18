#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite struct CodegenBackendCollectionRemoveFirstEdgeCasesTests {

    @Test func testCodegenCollectionRemoveFirstMutatesMutableList() throws {
        let source = """
        fun main() {
            val values = mutableListOf(10, 20, 30)
            println(values.removeFirst())
            println(values)
            val typed: MutableList<Int> = mutableListOf(40, 50)
            println(typed.removeFirst())
            println(typed)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRemoveFirstEdgeCases",
            expected:
                """
                10
                [20, 30]
                40
                [50]
                """ + "\n"
        )
    }
}

@Suite(.serialized)
struct CodegenBackendCollectionRemoveFirstOrNullEdgeCasesTests {

    @Test
    func testCodegenCollectionRemoveFirstOrNullMutatesMutableList() throws {
        let source = """
        fun main() {
            val values = mutableListOf(10, 20)
            println(values.removeFirstOrNull() ?: -1)
            println(values)
            println(values.removeFirstOrNull() ?: -1)
            println(values)
            println(values.removeFirstOrNull() ?: -1)
            println(values)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRemoveFirstOrNullEdgeCases",
            expected:
                """
                10
                [20]
                20
                []
                -1
                []
                """ + "\n"
        )
    }
}

@Suite(.serialized)
struct CodegenBackendCollectionRemoveLastEdgeCasesTests {
    @Test
    func testCodegenCollectionRemoveLastMutatesMutableList() throws {
        let source = """
        fun main() {
            val values = mutableListOf(10, 20, 30)
            println(values.removeLast())
            println(values)
            val typed: MutableList<Int> = mutableListOf(40, 50)
            println(typed.removeLast())
            println(typed)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "CollectionRemoveLastEdgeCases",
            expected:
                """
                30
                [10, 20]
                50
                [40]
                """ + "\n"
        )
    }

}
#endif
