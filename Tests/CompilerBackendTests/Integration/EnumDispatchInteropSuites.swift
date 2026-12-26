import Foundation
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct EnumBaseStringificationTests {
    @Test
    func libraryProducerOwnsDispatch() throws {
        for visibility in ["private ", ""] {
            try compileAndRun(
                source: """
                import enumapi.*
                fun main() {
                    val value = exposed()
                    println(callCount())
                    println(value)
                    println("$value")
                    println(value.toString())
                    val erased: Any = value
                    println(erased)
                    println(callCount())
                    println(other())
                    \(visibility.isEmpty ? "val direct: Enum<*> = E.A; println(callCount()); println(direct)" : "")
                }
                """,
                expected: "0\ndisplay-1\ndisplay-2\ndisplay-3\ndisplay-4\n4\nbase-5\n"
                    + (visibility.isEmpty ? "5\ndisplay-6\n" : ""),
                producer: """
                package enumapi
                private var calls = 0
                \(visibility)enum class E {
                    A { override fun toString(): String { calls += 1; return "display-$calls" } },
                    B;
                    override fun toString(): String { calls += 1; return "base-$calls" }
                }
                fun exposed(): Enum<*> = E.A
                fun other(): Enum<*> = E.B
                fun callCount(): Int = calls
                """,
                fromSource: false, optimization: 0
            )
        }
    }

    @Test
    func privateEnumWithoutTopLevelProperties() throws {
        try compileAndRun(
            source: "import enumapi.*\nfun main() { println(exposed()) }",
            expected: "second\n",
            producer: """
            package enumapi
            private enum class E {
                A { override fun toString(): String = "first" },
                B { override fun toString(): String = "second" }
            }
            fun exposed(): Enum<*> = E.B
            """,
            fromSource: false, optimization: 0
        )
    }

    private func compileAndRun(
        source: String, expected: String, producer: String? = nil,
        fromSource: Bool, optimization: Int
    ) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = fromSource ? nil : try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: optimization))
        var searchPaths: [String] = []
        if let producer {
            let input = directory.appendingPathComponent("producer.kt").path
            let output = directory.appendingPathComponent("EnumAPI").path
            try producer.write(toFile: input, atomically: true, encoding: .utf8)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "EnumAPI", inputs: [input], outputPath: output, emit: .library,
                target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib,
                allowDefaultStdlibLibrary: false
            )))
            searchPaths = [output + ".kklib"]
        }
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "EnumConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: searchPaths, target: defaultTargetTriple(), optLevel: level,
            stdlibLibraryPath: stdlib, allowDefaultStdlibLibrary: false
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expected)
        #expect(result.stderr.isEmpty)
    }
}

#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct ExpectActualEnumExecutionTests {
    @Test
    func enumToStringLinksAcrossConsumerImports() throws {
        let consumers = [
            "import x.E\nfun main(){println(E.A.toString())}",
            "import x.E.A\nfun main(){println(A.toString())}",
        ]
        for consumer in consumers {
            try compileAndRun(
                common: "package x\nexpect enum class E { A }",
                platform: "package x\nactual enum class E { A }",
                consumer: consumer,
                expected: "A\n",
                fromSource: false,
                optimization: 0
            )
        }
    }

    @Test
    func enumToStringLinksAcrossWildcardImport() throws {
        try compileAndRun(
            common: "package x\nexpect enum class E { A }",
            platform: "package x\nactual enum class E { A }",
            consumer: "import x.E.*\nfun main(){println(A.toString())}",
            expected: "A\n",
            fromSource: false,
            optimization: 0
        )
    }

    @Test func pairedEnumEntriesKeepDistinctIdentityAndNames() throws {
        try compileAndRun(
            common: "package x\nexpect enum class E { A, B }",
            platform: "package x\nactual enum class E { A, B }",
            consumer: """
            import x.E
            enum class P { A, B }
            fun main() {
                println(E.A === E.B)
                println(E.A != E.B)
                println(E.A.name)
                println(E.B.name)
                println(E.values().size)
                println(E.entries.size)
                println(E.valueOf("B").name)
                println(P.A === P.B)
            }
            """,
            expected: "false\ntrue\nA\nB\n2\n2\nB\nfalse\n",
            fromSource: false,
            optimization: 0
        )
    }

    @Test
    func actualEntriesKeepTheirNamesAndOrdinals() throws {
        try compileAndRun(
            common: "package x\nexpect enum class E { A, B }",
            platform: "package x\nactual enum class E { A, B, C }",
            consumer: """
            import x.E
            fun main() {
                println(E.A.toString())
                println(E.B.toString())
                println(E.C.toString())
                println(E.B.name)
                println(E.B.ordinal)
                println(E.values().size)
                println(E.entries.size)
                println(E.valueOf("C").toString())
            }
            """,
            expected: "A\nB\nC\nB\n1\n3\n3\nC\n",
            fromSource: false,
            optimization: 0
        )
    }

    private func compileAndRun(
        common: String,
        platform: String,
        consumer: String,
        expected: String,
        fromSource: Bool,
        optimization: Int
    ) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        try withTemporaryFiles(contents: [common, platform, consumer]) { inputs in
            let output = directory.appendingPathComponent("enum-consumer").path
            let options = CompilerOptions(
                moduleName: "ExpectActualEnum",
                inputs: inputs,
                outputPath: output,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                stdlibLibraryPath: fromSource ? nil : try testStdlibArtifactPath(),
                allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(
                makeTestDriver().runForTesting(options: options),
                context: "expect/actual enum consumer: \(consumer)"
            )
            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "Execution failed: \(result.stderr)")
            #expect(result.stdout == expected)
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif
