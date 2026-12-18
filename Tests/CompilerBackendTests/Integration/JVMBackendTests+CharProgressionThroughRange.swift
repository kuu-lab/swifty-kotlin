#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func charProgressionIteratorExposesNextChar() throws {
        try runRuntimeParity("""
        fun main() {
            val nextCharIterator = CharProgression.fromClosedRange('a', 'c', 1).iterator()
            println(nextCharIterator.nextChar())
            val nextIterator = CharProgression.fromClosedRange('a', 'c', 1).iterator()
            println(nextIterator.next())
        }
        """, expected: "a\na\n", mode: .jvmJar)
        
    }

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
    @Test(arguments: [EmitMode.jvmClass, .jvmJar])
    func kuu4638CharProgressionStepRunsAgainstRepositoryStdlib(mode: EmitMode) throws {
        let library = try ownStdlibRuntime()
        try withWorkspace { root in
            let source = """
            fun main() {
                try {
                    val chars: CharRange = 'a'..'e'
                    val open: OpenEndRange<Char> = chars
                    println(open.start)
                    println(('a'..'e' step 2).iterator().nextChar())
                    println(('a'..'e' step 2).toList())
                    println((CharProgression.fromClosedRange('f', 'a', -1) step 2).toList())
                } catch (e: Throwable) {
                    println("ERR:" + (e.message ?: "<null>"))
                }
            }
            """
            try assertJVMAppOutput(root: root, sources: [("hello.kt", source)], name: mode == .jvmJar ? "app.jar" : "classes", mode: mode, classpath: [library.path], mainClass: "HelloKt", expected: "a\na\n[a, c, e]\n[f, d, b]\n", expectEmptyStderr: true)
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
        }
    }
}
#endif
