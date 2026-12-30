#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func dataCopyUsesPrimaryPropertyOrderDespiteBodyProperties(mode: EmitMode) throws {
        let indices = 0..<48
        let properties = indices.map { "val p\($0): Int = \($0)" }.joined(separator: ", ")
        let updates = (0..<16).map { "w = w.copy(p\($0) = \(100 + $0))" }.joined(separator: "\n")
        try withWorkspace { root in
            try assertJVMOutputInWorkspace("""
                data class Wide(\(properties)) { val extra = 999 }
                data class Tiny(val a: Int, val b: String) { val extra = 999 }
                fun main() {
                    val original = Wide()
                    var w = original
                    \(updates)
                    println(w.p0 + w.p15 + w.p32 + w.p47)
                    println(w.component32())
                    println(w == original)
                    println(w.copy() == w)
                    println(w.toString().startsWith("Wide(p0=100, p1=101"))
                    println(w.extra)
                    println(Tiny(1, "s").copy(a=2))
                }
                """, root: root, expected: "294\n31\nfalse\ntrue\ntrue\n999\nTiny(a=2, b=s)\n",
                mode: mode, classpath: try m11Runtime().components(separatedBy: ":"))
        }
    }

    @Test(arguments: [31, 32, 33, 34])
    func dataCopyDefaultUsesWideValuesAcrossMaskWords(propertyCount: Int) throws {
        try withWorkspace { root in
            let wide: [Int: (type: String, initial: String, replacement: String)] = [
                0: ("Long", "9000000000L", "8000000000L"),
                1: ("Double", "1.25", "-2.5"),
                31: ("Long", "7000000000L", "6000000000L"),
                32: ("Double", "3.125", "-4.25")
            ]
            let indices = 0..<propertyCount
            let printed = [0, 1] + Array(30..<propertyCount)
            let properties = indices.map { "val p\($0): \(wide[$0]?.type ?? "Int")" }.joined(separator: ", ")
            let initial = indices.map { wide[$0]?.initial ?? "\($0)" }.joined(separator: ", ")
            let calls = (0...1).map { parity in
                let explicit = printed.filter { $0 % 2 == parity }.map { "p\($0) = \(wide[$0]?.replacement ?? "\($0 + 100)")" }
                return "show(original.copy(\(explicit.joined(separator: ", "))))"
            }.joined(separator: "\n")
            let expected = (0...1).flatMap { parity in
                printed.map { index in
                    if index % 2 == parity { return wide[index]?.replacement ?? "\(index + 100)" }
                    return wide[index]?.initial ?? "\(index)"
                }
            }.map { $0.hasSuffix("L") ? String($0.dropLast()) : $0 }.joined(separator: "\n") + "\n"

            let consumer = """
            fun show(value: Wide) {
                \(printed.map { "println(value.p\($0))" }.joined(separator: "\n"))
            }
            fun main() {
                val original = Wide(\(initial))
                \(calls)
            }
            """
            try runM4("data class Wide(\(properties))\n\(consumer)", expected: expected, mode: .jvmJar, root: root)

            try consumer.write(to: root.appendingPathComponent("Consumer.kt"), atomically: true, encoding: .utf8)
            let compileConsumer = try jvmTool(
                "kotlinc", ["Consumer.kt", "-classpath", "hello.jar", "-include-runtime", "-d", "consumer.jar"], root: root
            )
            try #require(compileConsumer.exitCode == 0, "\(compileConsumer.stderr)")
            let classpath = ["consumer.jar", "hello.jar"].map { root.appendingPathComponent($0).path }.joined(separator: ":")
            let execution = try java(["-cp", classpath, "ConsumerKt"])
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout == expected)
        }
    }

    @Test(arguments: [true, false])
    func dataCopyDefaultEnforcesTheJVMSlotLimit(fits: Bool) throws {
        try withWorkspace { root in
            let properties = (0..<125).map { "val p\($0): \(fits && $0 == 124 ? "Int" : "Long")" }.joined(separator: ", ")
            let result = try compile("data class Wide(\(properties))", root: root, mode: .jvmClass)
            if fits {
                try #require(result.0 == 0, "\(result.1.map(\.message))")
                let method = try javap(["-s", "-p", "-classpath", root.appendingPathComponent("classes").path, "Wide"])
                #expect(method.exitCode == 0)
                let descriptor = "(LWide;" + String(repeating: "J", count: 124) + "IIIIILjava/lang/Object;)LWide;"
                #expect(method.stdout.contains("copy$default("))
                #expect(method.stdout.contains("descriptor: \(descriptor)"))
            } else {
                #expect(result.0 != 0)
                #expect(result.1.contains { $0.message.contains("JVM data copy default parameter limit exceeded.") })
            }
        }
    }
}
#endif
