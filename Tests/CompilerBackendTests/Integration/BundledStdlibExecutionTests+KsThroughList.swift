@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    // Cached-stdlib output is covered by casePairStringFirstProperty in calls_generics.kt.
    @Test
    func testKsSymbolNameOnBundledClassPropertyExecutesThroughGetterBridge() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val pair = Pair("left", "right")
                println(pair.first)
            }
            """,
            moduleName: "KsSymbolNameProperty",
            expected: "left\n",
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [0, 2])
    func linkedListStringUsesPublicCollectionIdentity(optimization: Int) throws {
        let source = try diffCaseSource("java_linkedlist_self_string.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "[]\n[null, tail, (this Collection)]\n[null, tail, (this Collection)]\n[null, tail, (this Collection)]\n[[value], other, (this Collection)]\n",
            moduleName: "LinkedListSelfString",
            allowDefaultStdlibLibrary: true,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testListReduceAccumulatorContract() throws {
        try compileAndRunKotlin(
            try diffCaseSource("list_reduce_accumulator.kt", file: #filePath),
            expectedOutput: "6\n6\n6\n6\n6\n3\n7\n6\nuser\n42\nEmpty collection can't be reduced.\n",
            moduleName: "KUU2065ListReduce",
            allowDefaultStdlibLibrary: false
        )
    }
}
