#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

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
#endif
