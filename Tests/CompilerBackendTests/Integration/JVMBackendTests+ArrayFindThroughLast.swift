#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledArrayIteratorUsesOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val source = arrayOf<String?>("first", null)
                val iterator = source.iterator()
                source[0] = "updated"
                println(iterator.hasNext())
                println(iterator.next())
                println(iterator.next())
                println(iterator.hasNext())
                repeat(2) {
                    try {
                        iterator.next()
                    } catch (error: NoSuchElementException) {
                        println(error.javaClass.simpleName)
                    }
                }
                println(emptyArray<String>().iterator().hasNext())
            }
            """
            try source.write(to: root.appendingPathComponent("Probe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Probe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let bytecode = try javap(["-c", "-cp", app.path, "ProbeKt"])
            #expect(bytecode.stdout.contains("kotlin/jvm/internal/ArrayIteratorKt.iterator"))
            let official = try java(["-cp", app.path + ":" + m11Runtime(), "ProbeKt"])
            let candidate = try java(["-cp", app.path + ":" + stdlib.path, "ProbeKt"])
            #expect(candidate.stdout == "true\nupdated\nnull\nfalse\nNoSuchElementException\nNoSuchElementException\nfalse\n")
            #expect(candidate.stdout == official.stdout)

            // JVM exception messages are platform-specific: compare the same
            // stock consumer on both runtimes, then compile using only our metadata.
            let fixture = "arrayIteratorContracts.kt"
            let fixtureURL = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib").appendingPathComponent(fixture)
            let fixtureSource = try String(contentsOf: fixtureURL, encoding: .utf8)
            try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let stockJar = root.appendingPathComponent("iterator-stock.jar").path
            let ownJar = root.appendingPathComponent("iterator-own.jar").path
            let stockCompile = try jvmTool("kotlinc", [fixture, "-d", stockJar], root: root)
            try #require(stockCompile.exitCode == 0, "\(stockCompile.stderr)")
            let stockRun = try java(["-Xverify:all", "-cp", stockJar + ":" + m11Runtime(), "ArrayIteratorContractsKt"])
            try #require(stockRun.exitCode == 0, "\(stockRun.stderr)")
            #expect(stockRun.stderr.isEmpty)
            let ownCompile = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", stdlib.path, fixture, "-d", ownJar], root: root)
            try #require(ownCompile.exitCode == 0, "\(ownCompile.stderr)")
            for consumer in [stockJar, ownJar] {
                let run = try java(["-Xverify:all", "-cp", consumer + ":" + stdlib.path, "ArrayIteratorContractsKt"])
                #expect(run.exitCode == 0, "\(run.stderr)")
                #expect(run.stderr.isEmpty)
                #expect(run.stdout == stockRun.stdout)
            }
        }
    }
}

#endif
