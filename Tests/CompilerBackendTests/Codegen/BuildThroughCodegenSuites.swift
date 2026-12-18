#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BuildMapBFSCodegenTests {
    @Test(arguments: [false, true])
    func queueApplyAndDestructuredLetExecute(useLibrary: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let optLevel: OptimizationLevel = optimization == 0 ? .O0 : .O2
        let source = try diffCaseSource("build_map_queue_bfs.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "BuildMapQueueBFS",
            expected: "[0]\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: useLibrary
        )
        try assertKotlinOutput(
            source.replacingOccurrences(of: "= buildMap {", with: "= buildMap<Point,Int> {"),
            moduleName: "BuildMapExplicitQueueBFS",
            expected: "[0]\n",
            optLevel: optLevel,
            allowDefaultStdlibLibrary: useLibrary
        )
    }

    @Test(arguments: [false, true])
    func originalCountStepsBodyTraversesGarden(useLibrary: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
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
            allowDefaultStdlibLibrary: useLibrary
        )
    }
}

@Suite
struct CodegenBackendAnyReceiverArrayExtensionOverloadTests {
    @Test
    func anyReceiverArrayTypeCheckMatchesKotlin() throws {
        let source = """
        fun <T> Array<T>.getLength(): Int = size
        fun Any.getLength(): Int = if (this is Array<*>) size else -1

        fun box(): String {
            val array1: Array<String> = arrayOf("1", "2", "3")
            val array2: Any = arrayOf("1", "2", "3")
            if (array1.getLength() + array2.getLength() != 6) return "FAILURE"
            if ((42 as Any).getLength() != -1) return "FAILURE"
            return "OK"
        }

        fun main() {
            println(box())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "AnyReceiverArrayExtensionOverload",
            expected: "OK\n"
        )
    }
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
