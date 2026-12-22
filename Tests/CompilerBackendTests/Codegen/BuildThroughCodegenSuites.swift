#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BuildMapBFSCodegenTests {
    @Test(arguments: [0, 2])
    func queueApplyAndDestructuredLetExecute(optimization: Int) throws {
        let optLevel: OptimizationLevel = optimization == 0 ? .O0 : .O2
        let source = try diffCaseSource("build_map_queue_bfs.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "BuildMapQueueBFS",
            expected: "[0]\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: true
        )
        try assertKotlinOutput(
            source.replacingOccurrences(of: "= buildMap {", with: "= buildMap<Point,Int> {"),
            moduleName: "BuildMapExplicitQueueBFS",
            expected: "[0]\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test(arguments: [0, 2])
    func originalCountStepsBodyTraversesGarden(optimization: Int) throws {
        let optLevel: OptimizationLevel = optimization == 0 ? .O0 : .O2
        try assertKotlinOutput(
            diffCaseSource("build_map_day21_count_steps.kt", file: #filePath),
            moduleName: "BuildMapDay21CountSteps",
            expected: """
            []
            [0]
            [0, 1, 1, 2, 2, 2]
            [0, 1, 1, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 4, 5, 5, 5, 5, 5, 5, 5, 6, 6, 6, 6, 6, 6, 6]
            [0, 1, 1, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 4, 5, 5, 5, 5, 5, 5, 5, 6, 6, 6, 6, 6, 6, 6, 7, 7, 7, 7, 7, 7, 7, 7, 8, 8, 8, 8, 8, 8, 8, 8, 8, 9, 9, 9, 9, 9, 9, 9, 9, 10, 10, 10, 10, 10, 10, 10, 10]
            """ + "\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: true
        )
    }
}

@Suite
struct CodegenBackendAnyReceiverArrayExtensionOverloadTests {
}

@Suite
struct CodegenBackendArrayIndexOutOfBoundsExceptionTests {
    @Test
    func testCodegenCatchesArrayIndexOutOfBoundsException() throws {
        let source = """
        fun main() {
            try {
                throw ArrayIndexOutOfBoundsException("bad index")
            } catch (e: ArrayIndexOutOfBoundsException) {
                println("array-index")
            }

            try {
                throw ArrayIndexOutOfBoundsException()
            } catch (e: IndexOutOfBoundsException) {
                println("index")
            }
        }
        """

        try assertKotlinOutput(source, moduleName: "ArrayIndexOutOfBoundsExceptionCase", expected: "array-index\nindex\n")
    }
}
#endif
