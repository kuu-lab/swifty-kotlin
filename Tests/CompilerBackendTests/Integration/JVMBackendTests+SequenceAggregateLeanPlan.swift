#if canImport(Testing)
@testable import CompilerCore
import Testing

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
                mode: mode,
                classpath: runtime.components(separatedBy: ":")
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
                mode: mode,
                classpath: runtime.components(separatedBy: ":")
            )
            #expect(invalid.0 != 0)
            #expect(invalid.1.contains { $0.code == "KSWIFTK-SEMA-0024" })
        }
    }
}
#endif
