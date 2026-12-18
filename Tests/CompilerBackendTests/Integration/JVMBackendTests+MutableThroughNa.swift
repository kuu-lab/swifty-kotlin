#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledMutableListSortUsesOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val empty = mutableListOf<String>()
                val single = mutableListOf("one")
                val values = mutableListOf("b", "c", "a", "b")
                empty.sort()
                single.sort()
                values.sort()
                println(empty)
                println(single)
                println(values)
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let official = try java(["-cp", app.path + ":" + m11Runtime(), "ProbeKt"])
            let candidate = try java(["-cp", app.path + ":" + stdlib.path, "ProbeKt"])
            #expect(candidate.stdout == "[]\n[one]\n[a, b, b, c]\n")
            #expect(candidate.stdout == official.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test
    func mutableMapIteratorEntrySetValueWritesThroughToMap() throws {
        try runRuntimeParity("""
        fun main() {
            val map: MutableMap<String, Int> = mutableMapOf("key" to 1)
            val entry = map.iterator().next()
            println(entry.setValue(42))
            println(entry.value)
            println(map["key"])
        }
        """, expected: "1\n42\n42\n", mode: .jvmJar)
        
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibNaNPredicates(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        fun main() {
            println((0.0 / 0.0).isNaN())
            println((0.0f / 0.0f).isNaN())
            println((1.0 / 0.0).isNaN())
            println((-1.0f / 0.0f).isNaN())
            println(0.0.isNaN())
            println((-0.0f).isNaN())
            println(Double.NaN.isNaN())
            println(Float.Companion.NaN.isNaN())
            println(Double.POSITIVE_INFINITY)
            println(Float.NEGATIVE_INFINITY)
            println(Double.MIN_VALUE > 0.0)
            println(Float.MIN_VALUE > 0.0f)
            println(Double.MAX_VALUE > Double.MIN_VALUE)
            println(Float.MAX_VALUE > Float.MIN_VALUE)
            println(Double.SIZE_BITS)
            println(Float.SIZE_BYTES)
        }
        """,
            expected: "true\ntrue\nfalse\nfalse\nfalse\nfalse\ntrue\ntrue\nInfinity\n-Infinity\ntrue\ntrue\ntrue\ntrue\n64\n4\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}
#endif
