#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charProgressionFirstAndLastCannotBeOverridden() throws {
        try withWorkspace { root in
            for property in ["first", "last"] {
                let result = try m22Build(
                    root: root,
                    sources: [(property + ".kt", """
                    class Letters : CharProgression('a', 'z', 1) {
                        override val \(property): Char get() = 'm'
                    }
                    """)],
                    name: property + ".jar"
                )
                #expect(result.1 == 1, "\(property)")
                assertExpectedDiagnostics([
                    .error("KSWIFTK-SEMA-FINAL", containing: "'\(property)' in 'CharProgression'")
                ], in: result.2)
            }
        }
    }
}

extension JVMBackendTests {
    @Test
    func precompiledCharRangeLinksAgainstOwnStdlib() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val letters = CharRange('a', 'c')
                val range: ClosedRange<Char> = letters
                val open: OpenEndRange<Char> = letters
                println(range.start)
                println(range.endInclusive)
                println(open.endExclusive)
                println('b' in range)
                println('d' in open)
                val cursor = letters.iterator()
                println(cursor.nextChar())
                println(cursor.next())
                val backwards = CharProgression.fromClosedRange('f', 'a', -2)
                println(backwards.last)
                println(backwards.joinToString())
                println(CharRange.EMPTY.isEmpty())
            }
            """
            try source.write(to: root.appendingPathComponent("CharRangeProbe.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["CharRangeProbe.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let args = ["-Xverify:all", "-cp"]
            let reference = try java(args + [app.path + ":" + (try m11Runtime()), "CharRangeProbeKt"])
            let run = try java(args + [app.path + ":" + stdlib.path, "CharRangeProbeKt"])
            #expect(run.stdout == reference.stdout)

            let fixtures = URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Fixtures/JVMOwnStdlib")
            let fixture = "primitiveUntilABI.kt"
            let fixtureSource = try String(contentsOf: fixtures.appendingPathComponent(fixture), encoding: .utf8)
            let expected = try String(contentsOf: fixtures.appendingPathComponent("primitiveUntilABI.out"), encoding: .utf8)
            try fixtureSource.write(to: root.appendingPathComponent(fixture), atomically: true, encoding: .utf8)
            let external = root.appendingPathComponent("primitive-until.jar").path
            let compilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", stdlib.path, fixture, "-d", external], root: root)
            try #require(compilation.exitCode == 0, "\(compilation.stderr)")
            let externalRun = try java(["-Xverify:all", "-cp", external + ":" + stdlib.path, "PrimitiveUntilABIKt"])
            #expect(externalRun.exitCode == 0, "\(externalRun.stderr)")
            #expect(externalRun.stderr.isEmpty)
            #expect(externalRun.stdout == expected)
            try assertJVMOutputInWorkspace(fixtureSource, root: root, expected: expected, moduleName: "PrimitiveUntilABI", inputName: fixture, classpath: [stdlib.path], mainClass: "PrimitiveUntilABIKt", useJarLauncher: false, javaOptions: ["-Xverify:all"])

            // Stock compiler lowering of the primitive language member must
            // target exactly the new physical until overloads.
            let halfOpenFixture = "primitiveRangeUntilMetadata.kt"
            let halfOpenSource = try String(contentsOf: fixtures.appendingPathComponent(halfOpenFixture), encoding: .utf8)
            let halfOpenExpected = try String(contentsOf: fixtures.appendingPathComponent("primitiveRangeUntilMetadata.out"), encoding: .utf8)
            try halfOpenSource.write(to: root.appendingPathComponent(halfOpenFixture), atomically: true, encoding: .utf8)
            let halfOpen = root.appendingPathComponent("primitive-range-until.jar").path
            let halfOpenCompilation = try jvmTool("kotlinc", ["-no-stdlib", "-no-reflect", "-classpath", stdlib.path, halfOpenFixture, "-d", halfOpen], root: root)
            try #require(halfOpenCompilation.exitCode == 0, "\(halfOpenCompilation.stderr)")
            let halfOpenRun = try java(["-Xverify:all", "-cp", halfOpen + ":" + stdlib.path, "PrimitiveRangeUntilMetadataKt"])
            #expect(halfOpenRun.exitCode == 0, "\(halfOpenRun.stderr)")
            #expect(halfOpenRun.stderr.isEmpty)
            #expect(halfOpenRun.stdout == halfOpenExpected)
        }
    }
}
#endif
