#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func ownStdlibAnyConstructorBuildsJavaLangObject(mode: EmitMode) throws {
        let library = try ownStdlibLibrary()
        try assertJVMOutput(
            """
        class Holder(val owner: Any?) {
            fun ownedBy(candidate: Any): Boolean = owner == candidate
        }
        fun same(left: Any?, right: Any): Boolean = left == right
        fun main() {
            val first = Any()
            val second = Any()
            println(first == second)
            println(same(first, first))
            println(same(null, Any()))
            println(Holder(first).ownedBy(first))
            println(Holder(null).ownedBy(Any()))
            println(first.hashCode() == first.hashCode())
            println(listOf<Any>(Any(), "s").size)
        }
        """,
            expected: "false\ntrue\nfalse\ntrue\nfalse\ntrue\n2\n",
            mode: mode,
            classpath: [library.path],
            useJarLauncher: false
        )
    }
}

extension JVMBackendTests {
    @Test
    func namedContextReorderedAndVarargArgumentsPreserveJvmEvaluationOrder() throws {
        try withWorkspace { root in
            let source = """
                var trace = ""
                fun mark(label: String, value: String): String { trace += label; return value }
                fun markInt(label: String, value: Int): Int { trace += label; return value }

                fun pair(first: String, second: String): String = first + second

                context(left: String, right: String)
                fun contextual(prefix: String): String = "$left:$right:$prefix"

                fun collect(prefix: String, vararg values: Int, suffix: String): String =
                    "$prefix:${values.size}:$suffix"

                fun main() {
                    println(pair(second = mark("B", "2"), first = mark("A", "1")) + ":" + trace)
                    trace = ""
                    println(contextual(right = mark("R", "r"), prefix = mark("P", "p"), left = mark("L", "l")) + ":" + trace)
                    trace = ""
                    println(collect(mark("P", "p"), markInt("1", 1), markInt("2", 2), suffix = mark("S", "s")) + ":" + trace)
                }
                """
            let result = try compile(source, root: root, mode: .jvmJar)
            #expect(result.0 == 0, "\(result.1.map(\.message))")
            guard result.0 == 0 else { return }

            let runtime = try m11Runtime()
            let artifact = root.appendingPathComponent("hello.jar").path
            let execution = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(execution.stdout == "12:BA\nl:r:p:RPL\np:2:s:P12S\n")
            #expect(execution.stderr.isEmpty)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func integerArithmeticOverflowsBeforeContextualLongConversion(mode: EmitMode) throws {
        let source = """
        fun overflow(): Long = 2147483647 + 1
        fun main() {
            val sum: Long = 2147483647 + 1
            val product: Long = 100000 * 100000
            println(sum); println(overflow()); println(product)
            println(2147483647L + 1L)
            println(Long.MAX_VALUE + 1L); println(Long.MIN_VALUE - 1L)
            println('a' - 'b'); println('a' + 2); println('a' - 2)
            println(2 + 3); println(7.5 / 2.5)
        }
        """
        let library = try ownStdlibRuntime()
        try assertJVMOutput(source, expected: "-2147483648\n-2147483648\n1410065408\n2147483648\n-9223372036854775808\n9223372036854775807\n-1\nc\n_\n5\n3.0\n", mode: mode, classpath: [library.path], useJarLauncher: false)
    }
}
#endif
