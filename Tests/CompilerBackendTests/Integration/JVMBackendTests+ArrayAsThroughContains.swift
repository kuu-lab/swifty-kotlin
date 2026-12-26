#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledArrayContainsLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            data class Entry(val key: Int)
            fun main() {
                val entries = arrayOf(Entry(1), null, Entry(2))
                println(Entry(2) in entries)
                println(Entry(3) in entries)
                println(null in entries)
                println(null in emptyArray<Entry?>())
            }
            """
            try source.write(to: root.appendingPathComponent("ArrayProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["ArrayProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "ArrayProbeKt"])
            #expect(run.stdout == "true\nfalse\ntrue\nfalse\n")

            let fixture = "cloneableCoreMetadata.kt"
            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let fixtureSource = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("cloneableCoreMetadata.out"), encoding: .utf8)
            try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let external = root.appendingPathComponent("cloneable-core.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", stdlib.path, fixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let ownRun = try java(["-Xverify:all", "-cp", external + ":" + stdlib.path, "CloneableCoreMetadataKt"])
            #expect(ownRun.exitCode == 0, "\(ownRun.stderr)")
            #expect(ownRun.stderr.isEmpty)
            #expect(ownRun.stdout == expected)
        }
    }
}
#endif
