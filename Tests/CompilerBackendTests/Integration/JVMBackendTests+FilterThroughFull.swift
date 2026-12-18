#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func reifiedIterableFilteringKeepsOrderAndNullableMatches() throws {
        let stdlib = try ownStdlibLibrary()
        let source = """
        interface Marker
        class Entry(val name: String) : Marker
        inline fun <reified T> selected(values: Iterable<*>): List<T> = values.filterIsInstance<T>()
        fun main() {
            val values: List<Any?> = listOf(Entry("first"), "keep", null, Entry("second"), 4)
            println(values.filterIsInstance<Entry>().map { it.name }.joinToString())
            println(selected<String?>(values).joinToString())
            println(selected<Int>(values).joinToString())
        }
        """
        try assertJVMOutput(source, expected: "first, second\nkeep, null\n4\n", moduleName: "M22", inputName: "Main.kt", classpath: [stdlib.path], mainClass: "MainKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])
    }
}

extension JVMBackendTests {
    @Test
    func precompiledFloatingPointRangeCoercionUsesOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val floats = 0.0f..1.0f
                val closed: ClosedRange<Float> = floats
                println(closed.start)
                println(0.5f in closed)
                println((-0.5f).coerceIn(floats))
                println(0.5f.coerceIn(floats))
                println(1.5f.coerceIn(floats))
                println(Float.NaN.coerceIn(floats).isNaN())
                println((-0.0f).coerceIn(floats).toRawBits())
                val doubles = -1.0..1.0
                println(2.0.coerceIn(doubles))
                try {
                    println(0.0.coerceIn(1.0..0.0))
                } catch (_: IllegalArgumentException) {
                    println("empty")
                }
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let official = try java(["-cp", app.path + ":" + m11Runtime(), "ProbeKt"])
            let candidate = try java(["-cp", app.path + ":" + stdlib.path, "ProbeKt"])
            #expect(candidate.stdout == "0.0\ntrue\n0.0\n0.5\n1.0\ntrue\n-2147483648\n1.0\nempty\n")
            #expect(candidate.stdout == official.stdout)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func closedFloatingPointRangesSupportContains(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try assertJVMOutput(
            """
        fun main() {
            println((1.0..2.0).contains(1.5))
            println((1.0..2.0).contains(2.5))
            println((1.0f..2.0f).contains(1.5f))
            println((1.0f..2.0f).contains(2.5f))
            println((2.0..1.0).isEmpty())
            println((2.0f..1.0f).isEmpty())
            val doubleRange = 1.0..2.0
            val floatRange = 1.0f..2.0f
            println(doubleRange.contains(2.0))
            println(floatRange.contains(2.0f))
        }
        """,
            expected: "true\nfalse\ntrue\nfalse\ntrue\ntrue\ntrue\ntrue\n",
            mode: mode,
            classpath: runtime.components(separatedBy: ":"),
            useJarLauncher: false
        )
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func fullValueClassesSupportAbstractInheritance(mode: EmitMode) throws {
        let source = """
            abstract value class Base {
                abstract val first: String
                fun fakeOverridden(): String = first
            }
            abstract value class Child() : Base()
            class Concrete(override val first: String) : Child()
            @JvmInline value class InlineCount(val value: Int)
            fun main() {
                println(Concrete("ok").fakeOverridden())
                println(InlineCount(7).value)
            }
            """
        let runtime = try m11Runtime()
        try assertJVMOutput(source, expected: "ok\n7\n", mode: mode, flags: ["full-value-classes"], runtimeClasspath: runtime.components(separatedBy: ":"), useJarLauncher: false)
    }
}
#endif
