#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendListGroupingLeanRewriteTests {
    @Test
    func groupingAndAssociationPreserveCapturedSelectorsDuplicatesAndEmptyInputs() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 3, 4, 5)
            val modulus = 2
            val offset = 100
            println(values.groupBy { it % 2 })
            println(values.groupBy({ it % 2 }, { it * 10 }))
            println(values.groupBy { it % modulus })
            println(values.groupBy({ it % modulus }, { it + offset }))
            println(values.associateBy { it % 2 })
            println(values.associateBy({ it % 2 }, { it * 10 }))
            println(values.associateBy { it % modulus })
            println(values.associateBy({ it % modulus }, { it + offset }))
            val empty = emptyList<Int>()
            println(empty.groupBy { it % 2 })
            println(empty.groupBy({ it % modulus }, { it + offset }))
            println(empty.associateBy { it % 2 })
            println(empty.associateBy({ it % modulus }, { it + offset }))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ListGroupingLeanRewrite",
            expected: """
            {1=[1, 3, 5], 0=[2, 4]}
            {1=[10, 30, 50], 0=[20, 40]}
            {1=[1, 3, 5], 0=[2, 4]}
            {1=[101, 103, 105], 0=[102, 104]}
            {1=5, 0=4}
            {1=50, 0=40}
            {1=5, 0=4}
            {1=105, 0=104}
            {}
            {}
            {}
            {}
            """
        )
    }
}

@Suite
struct CodegenBackendListMinusElementOperatorsTests {

    @Test
    func testCodegenListMinusElementRemovesFirstMatchingValue() throws {
        let source = """
        fun main() {
            val values = listOf(1, 2, 2, 3)
            println(values.minusElement(2))
            println(values.minusElement(element = 9))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ListMinusElementOperators",
            expected:
                """
                [1, 2, 3]
                [1, 2, 2, 3]
                """ + "\n"
        )
    }
}
#endif
