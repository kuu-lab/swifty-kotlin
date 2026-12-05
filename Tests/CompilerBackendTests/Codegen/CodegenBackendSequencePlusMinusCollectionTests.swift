@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendSequencePlusMinusCollectionTests {

    @Test
    func sequencePlusMinusSelectsCollectionAndElementPaths() throws {
        let source = """
        fun main() {
            println(sequenceOf(1, 2, 2, 3).plus(sequenceOf(4)).toList())
            println(sequenceOf(1, 2, 2, 3).plus(listOf(4)).toList())
            println(sequenceOf(1, 2, 2, 3).plus(arrayOf(4)).toList())
            println(sequenceOf(1, 2, 2, 3).plus(4).toList())
            println(sequenceOf(1, 2, 2, 3).plusElement(4).toList())
            println(sequenceOf(1, 2, 2, 3).plus(setOf(4)).toList())

            println(sequenceOf(1, 2, 2, 3).minus(2).toList())
            println(sequenceOf(1, 2, 2, 3).minusElement(2).toList())
            println(sequenceOf(1, 2, 2, 3).minus(listOf(2)).toList())
            println(sequenceOf(1, 2, 2, 2, 3, 3).minus(listOf(2, 2, 3)).toList())
            println(sequenceOf(1, 2, 2, 3).minus(emptyList<Int>()).toList())
            println(sequenceOf(1, 2, 2, 3).minus(arrayOf(2)).toList())
            println(sequenceOf(1, 2, 2, 3).minus(sequenceOf(2)).toList())
            println(sequenceOf(1, 2, 2, 3).minus(setOf(2)).toList())

            val mapping = mapOf("key" to 1)
            println(sequenceOf(mapping).plus(mapping).toList())
            println(sequenceOf(mapping, mapping).minus(mapping).toList())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SequencePlusMinusCollection",
            expected: """
            [1, 2, 2, 3, 4]
            [1, 2, 2, 3, 4]
            [1, 2, 2, 3, 4]
            [1, 2, 2, 3, 4]
            [1, 2, 2, 3, 4]
            [1, 2, 2, 3, 4]
            [1, 2, 3]
            [1, 2, 3]
            [1, 3]
            [1]
            [1, 2, 2, 3]
            [1, 3]
            [1, 3]
            [1, 3]
            [{key=1}, {key=1}]
            [{key=1}]

            """
        )
    }
}
