#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func scalarMemberEqualsBoxesReceiverAndArgument(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                println('a'.equals('b'))
                println('a'.equals('a'))
                val c: Char = 'x'
                println(c.equals('x'))
                println(c.equals('y'))
                println(c.equals("x"))
                println(c.equals(null))
                println(c.equals(120))
                println('a'.equals(97))
                println(1.equals(1))
                println(1.equals(1L))
                println(1L.equals(1L))
                println(true.equals(true))
                println(true.equals(1))
                println(1.5.equals(1.5))
                println(1.5f.equals(1.5f))
                println(Double.NaN.equals(Double.NaN))
                println((-0.0).equals(0.0))
                println(127.toByte().equals(127.toByte()))
                println(1.toShort().equals(1.toShort()))
            }
            """, expected: "false\ntrue\ntrue\nfalse\nfalse\nfalse\nfalse\nfalse\ntrue\nfalse\ntrue\ntrue\nfalse\ntrue\ntrue\ntrue\nfalse\ntrue\ntrue\n", mode: mode, root: root)
        }
    }

    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func scalarMemberEqualsOnNullableReceivers(mode: EmitMode) throws {
        try withWorkspace { root in
            try runM11("""
            fun main() {
                val nc: Char? = 'x'
                println(nc?.equals('x'))
                println(nc?.equals('y'))
                val missing: Char? = null
                println(missing?.equals('x'))
                println((nc as Any?)?.equals('x'))
                val ni: Int? = 5
                println(ni?.equals(5))
                println(ni?.equals(5L))
            }
            """, expected: "true\nfalse\nnull\ntrue\ntrue\nfalse\n", mode: mode, root: root)
        }
    }
}

extension JVMBackendTests {
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func sequenceAggregatesUseLeanPlansAndMatchKotlin(mode: EmitMode) throws {
        let runtime = try m11Runtime()
        try withWorkspace { root in
            let source = #"""
            fun main() {
                println(sequenceOf(1.toByte(), 2.toByte()).sum())
                println(sequenceOf(10, 20).sum())
                println(sequenceOf(30L, 40L).sum())
                println(sequenceOf(1.25, 2.75).sum())
                println(sequenceOf(2L, 4L).average())
                println(sequenceOf<Int>().sum())
                println(sequenceOf<Double>().average().isNaN())
            }
            """#
            let compilation = try compile(
                source,
                root: root,
                mode: mode
            )
            #expect(compilation.0 == 0, "\(compilation.1.map(\.message))")

            let artifact = root.appendingPathComponent(mode == .jvmJar ? "hello.jar" : "classes").path
            let candidate = try java(["-cp", artifact + ":" + runtime, "HelloKt"])
            #expect(candidate.stdout == "3\n30\n70\n4.0\n3.0\n0\ntrue\n")
            #expect(candidate.stderr.isEmpty)

            let referenceCompile = try jvmTool(
                "kotlinc",
                ["hello.kt", "-cp", runtime, "-d", "reference.jar"],
                root: root
            )
            try #require(referenceCompile.exitCode == 0, "\(referenceCompile.stderr)")
            let reference = try java([
                "-cp", root.appendingPathComponent("reference.jar").path + ":" + runtime,
                "HelloKt",
            ])
            #expect(candidate.stdout == reference.stdout)
            #expect(reference.stderr.isEmpty)
        }

        try withWorkspace { root in
            let invalid = try compile(
                "fun main() { println(sequenceOf(\"not numeric\").sum()) }",
                root: root,
                mode: mode
            )
            #expect(invalid.0 != 0)
            #expect(invalid.1.contains { $0.code == "KSWIFTK-SEMA-0024" })
        }
    }
}
#endif
