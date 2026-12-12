#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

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
