#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func nullableSAMConversionsPreserveNullAndEvaluateOnce(mode: EmitMode) throws {
        try assertJVMOutput(
            """
        fun interface Action { fun run() }
        var reads = 0
        var calls = 0
        fun create(present: Boolean): (() -> Unit)? {
            reads++
            return if (present) ({ calls++ }) else null
        }
        fun accept(action: Action?): Boolean { action?.run(); return action == null }
        fun main() {
            println(accept(create(false)))
            println(accept(create(true)))
            val absent: (() -> Unit)? = null
            val present: (() -> Unit)? = { calls += 2 }
            val direct: () -> Unit = { calls += 4 }
            println(accept(absent))
            println(accept(present))
            println(accept(direct))
            println(accept(null))
            println(accept { calls += 8 })
            println(reads)
            println(calls)
        }
        """,
            expected: "true\nfalse\ntrue\nfalse\nfalse\ntrue\nfalse\n2\n15\n",
            mode: mode,
            useJarLauncher: false
        )
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func customNumberSubclassDispatchesJvmConversionOverrides(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            class Whole(private val number: Int) : Number() {
                override fun toByte(): Byte = number.toByte()
                override fun toDouble(): Double = number.toDouble()
                override fun toFloat(): Float = number.toFloat()
                override fun toInt(): Int = number
                override fun toLong(): Long = number.toLong()
                override fun toShort(): Short = number.toShort()
            }

            class CustomConversions : Number() {
                override fun toByte(): Byte = 1
                override fun toShort(): Short = 2
                override fun toInt(): Int = 3
                override fun toLong(): Long = 4L
                override fun toFloat(): Float = 5.0f
                override fun toDouble(): Double = 6.0
            }

            fun printConversions(value: Number) {
                println(value.toByte())
                println(value.toShort())
                println(value.toInt())
                println(value.toLong())
                println(value.toFloat())
                println(value.toDouble())
            }

            fun main() {
                println(Whole(7).toInt())
                printConversions(Whole(7))
                printConversions(CustomConversions())
                val primitive: Number = 7
                printConversions(primitive)
            }
            """, expected: "7\n7\n7\n7\n7\n7.0\n7.0\n1\n2\n3\n4\n5.0\n6.0\n7\n7\n7\n7\n7.0\n7.0\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func numericModMatchesKotlin(mode: EmitMode) throws {
        try assertJVM(
            try diffCaseSource("jvm_runtime_numeric_mod.kt", file: #filePath),
            "2\n1\n-2\n-2\nuser:5\n43\n83\n0\nzero divisor\nInfinity\n-Infinity\n1.0\n-Infinity\ntrue\nInfinity\ntrue\ntrue\nInfinity\n",
            mode: mode
        )
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func importedObjectMembersKeepTheirSingletonInNullableExtensions(mode: EmitMode) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/JVMOwnStdlib")
        let source = try String(contentsOf: fixtures.appendingPathComponent("objectImportedDispatchReceivers.kt"), encoding: .utf8)
        let expected = try String(contentsOf: fixtures.appendingPathComponent("objectImportedDispatchReceivers.out"), encoding: .utf8)
        try runRuntimeParity(source, expected: expected, mode: mode)
        
    }
}
#endif
