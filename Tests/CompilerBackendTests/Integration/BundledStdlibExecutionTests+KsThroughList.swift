@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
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

    @Test
    func testOptimizedKsSymbolNamePropertyUsesRuntimeBridgeABI() throws {
        try assertKotlinOutput(
            """
            fun main() {
                val pair = Pair("left", "right")
                println(pair.first)
            }
            """,
            moduleName: "OptimizedKsSymbolNameProperty",
            expected: "left\n",
            optLevel: .O2
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func linkedListStringUsesPublicCollectionIdentity(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("java_linkedlist_self_string.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "[]\n[null, tail, (this Collection)]\n[null, tail, (this Collection)]\n[null, tail, (this Collection)]\n[[value], other, (this Collection)]\n",
            moduleName: "LinkedListSelfString",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func listBuilderKeepsMutableTypeAndFreezes(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("list_builder_erased_receiver.kt", file: #filePath)
        try compileAndRunKotlin(
            source,
            expectedOutput: "[1, 2]\ntrue\nfalse\ntrue\nfrozen\n[1, 2]\n",
            moduleName: "ListBuilderErasedReceiver",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func listOfNotNullFiltersValuesWithBundledStdlib(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("list_of_not_null.kt", file: #filePath),
            expectedOutput: "[1, 2, 3]\n[]\n[a, b]\n[]\n[9]\n[]\n",
            moduleName: "ListOfNotNullBundledStdlib",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func listOfNotNullSpreadSelectsVararg(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("list_of_not_null_spread.kt", file: #filePath),
            expectedOutput: "[4, 5]\n[1, 4, 5, 8]\n[]\n[9]\n1\n3\n",
            moduleName: "ListOfNotNullSpread",
            allowDefaultStdlibLibrary: fromArtifact,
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
