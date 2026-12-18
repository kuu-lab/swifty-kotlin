#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu2880AnonymousObjectJavaClassNameMatchesKotlinc(mode: EmitMode) throws {
        let source = """
        interface I { fun f(): String }
        fun main() {
            val o = object : I { override fun f() = "x" }
            println("'${o.javaClass.simpleName}'")
            println("'${o.javaClass.name}'")
        }
        """
        try assertJVMOutput(source, expected: "''\n'HelloKt$main$o$1'\n", mode: mode)
    }
}

extension JVMBackendTests {
    @Test
    func m11WhenSubjectRangeMembershipBranches() throws {
        try withWorkspace { root in
            let source = """
            fun subject(): Int {
                println("subject")
                return 3
            }
            fun main() {
                println(when (val x = subject()) { in 1..5 -> "in"; else -> "out" })
                println(when (6) { !in 1..5 -> "outside"; else -> "inside" })
                println(when (3) { !in 1..5 -> "outside"; else -> "inside" })
            }
            """
            let expected = "subject\nin\noutside\ninside\n"
            let runtime = try m11Runtime()
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let result = try compile(source, root: root, mode: mode)
                let diagnostics = result.1.map(\.message).joined(separator: "\n")
                try #require(result.0 == 0, Comment(rawValue: diagnostics))

                let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
                let execution = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
                #expect(execution.stdout == expected)
                #expect(execution.stderr.isEmpty)
            }
        }
    }
}

extension JVMBackendTests {
    @Test
    func userDefinedRangeToMaterializesIntRange() throws {
        try withWorkspace { root in
            let source = """
            val topRange = 1..3
            class V(val d: Int) { operator fun rangeTo(o: V) = d..o.d }
            fun main() {
                val r = V(1)..V(3)
                for (i in r) println(i)
                for (i in V(4)..V(5)) println(i)
                println(r)
                println(r.first)
                println(2 in V(1)..V(5))
                println(9 in V(1)..V(5))
                println(topRange)
            }
            """
            let expected = "1\n2\n3\n4\n5\n1..3\n1\ntrue\nfalse\n1..3\n"
            let runtime = try m11Runtime()
            for mode in [EmitMode.jvmClass, .jvmJar] {
                let result = try compile(source, root: root, mode: mode)
                let diagnostics = result.1.map(\.message).joined(separator: "\n")
                try #require(result.0 == 0, Comment(rawValue: diagnostics))

                let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
                let execution = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
                #expect(execution.stdout == expected)
                #expect(execution.stderr.isEmpty)
            }
        }
    }
}
#endif
