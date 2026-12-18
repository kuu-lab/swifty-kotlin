@testable import CompilerCore
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func testLocalFunctionVarargArrays() throws {
        try compileAndRunKotlin(
            """
            class T {
                fun f() {
                    fun va(vararg a: String): Array<out String> = a
                    println(va("x", "y").size)
                }
            }
            fun main() {
                T().f()
                fun va(vararg a: String): Array<out String> = a
                println(va("x", "y").size)
            }
            """,
            expectedOutput: "2\n2\n",
            moduleName: "KUU1684LocalFunctionVarargArrays"
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testMapDestructuringUnboxesPrimitiveValues(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val edgeWeights = mapOf("B" to 7.0)
                for ((vertex, edgeWeight) in edgeWeights) {
                    println("$vertex: ${5.0 + edgeWeight}")
                }
            }
            """,
            expectedOutput: "B: 12.0\n",
            moduleName: "MapDestructuringPrimitiveABI",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }

    @Test(arguments: [true, false])
    func testMapViewIterationUsesRuntimeLinks(allowDefaultStdlibLibrary: Bool) throws {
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
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func mathExternalBridgeKeepsPrimitiveArguments(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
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
