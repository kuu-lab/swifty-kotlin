@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {

    @Test
    func testMapViewIterationUsesRuntimeLinks() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val m = mapOf("k" to "v")
                for (e in m.entries) { println("e:${e.key}->${e.value}") }
                for (k in m.keys) { println("k:$k") }
                for (v in m.values) { println("v:$v") }
                val mm = mutableMapOf("a" to 1)
                for (e in mm.entries) { println("me:${e.key}->${e.value}") }
            }
            """,
            expectedOutput: "e:k->v\nk:k\nv:v\nme:a->1\n",
            moduleName: "MapViewRuntimeLinks",
            allowDefaultStdlibLibrary: true
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true], [0, 2])
    func mathExternalBridgeKeepsPrimitiveArguments(fromArtifact: Bool, optimization: Int) throws {
        try compileAndRunKotlin(
            try diffCaseSource("java_lang_math_external_bridge.kt", file: #filePath),
            expectedOutput: String(repeating: "true\n", count: 9),
            moduleName: "MathExternalBridgeABI",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}
