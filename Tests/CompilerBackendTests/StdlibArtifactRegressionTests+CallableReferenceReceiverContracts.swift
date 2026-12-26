@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing
import TestStdlibCache

extension StdlibArtifactRegressionTests {

    @Test
    func testBoundCallableReferenceReceiverAcrossStdlibSurfaces() throws {
        TestStdlibCache.shared.prepare()
        let artifactPath = try #require(
            CompilerOptions.defaultStdlibLibraryPath,
            "Expected the content-addressed fresh stdlib artifact"
        )
        let source = """
        class Generic<P : Any>(val p: P)

        class Host {
            fun t() {}
            val v = "OK"
        }

        fun <T, R> apply(value: T, block: (T) -> R): R = block(value)

        fun box(): String {
            Generic(Host()).p::class
            (Generic(Host()).p::t).let { it() }
            return (Generic(Host()).p::v).let { it() }
        }

        fun main() {
            // The typed, ordinary-receiver, and generic-HOF cases are controls
            // for the untyped reference passed to the generic extension receiver.
            ((Host()::t) as () -> Unit).let { it() }
            Host().let { it.t() }
            apply(Host()::t) { it() }
            val local: () -> Unit = Host()::t
            local()
            println(box())
        }
        """

        let surfaces: [(name: String, libraryPath: String?)] = [
            ("source", nil),
            ("fresh .kklib", artifactPath),
        ]

        for (surface, libraryPath) in surfaces {
            let output = try runBoundCallableReferenceReceiver(
                source,
                moduleName: "KUU2304BoundCallableReceiver_\(surface)_0",
                stdlibLibraryPath: libraryPath,
                optLevel: OptimizationLevel.O0
            )
            #expect(
                output == "OK\n",
                "Unexpected output using \(surface) at \(OptimizationLevel.O0): \(String(reflecting: output))"
            )
        }
    }
}

private func runBoundCallableReferenceReceiver(
    _ source: String,
    moduleName: String,
    stdlibLibraryPath: String?,
    optLevel: OptimizationLevel
) throws -> String {
    var output = ""
    try withTemporaryFile(contents: source) { inputPath in
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        defer { try? FileManager.default.removeItem(atPath: outputBase) }

        let context = CompilationContext(
            options: CompilerOptions(
                moduleName: moduleName,
                inputs: [inputPath],
                outputPath: outputBase,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: optLevel,
                includeStdlib: stdlibLibraryPath == nil,
                stdlibLibraryPath: stdlibLibraryPath,
                allowDefaultStdlibLibrary: false
            ),
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )

        try runToKIR(context)
        try assertNoDiagnosticErrors(context)
        try LoweringPhase().run(context)
        try CodegenPhase().run(context)
        try LinkPhase().run(context)

        let result = try CommandRunner.run(executable: outputBase, arguments: [])
        guard result.exitCode == 0 else {
            throw TestCompilationFailure(
                description: "Execution failed with exit \(result.exitCode): \(result.stderr)"
            )
        }
        output = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
    }
    return output
}

extension StdlibArtifactRegressionTests {
    @Test(arguments: [true, false], [0, 2])
    func testBoundInnerConstructorReferenceThroughSourceAndFreshArtifact(
        fromSource: Bool,
        optimization: Int
    ) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = """
        open class A(val prefix: String) {
            inner class I(val suffix: String) { fun result(): String = prefix + ":" + suffix }
        }
        class B(prefix: String) : A(prefix)
        var ownerCreations = 0
        fun makeOwner(): B {
            ownerCreations += 1
            return B("outer")
        }
        class SimpleOuter { inner class Empty { fun value(): String = "OK" } }
        abstract class OriginalA {
            inner class InnerInA { fun returnOk(): String = "OK" }
        }
        class OriginalB : OriginalA()
        fun originalBox(a: OriginalA): String {
            if (a is OriginalB) {
                val factory = a::InnerInA
                return factory().returnOk()
            }
            return "error"
        }

        fun main() {
            val factory: (String) -> A.I = makeOwner()::I
            println(factory("one").result())
            println(factory("two").result())
            println(ownerCreations)
            val zeroArgumentFactory: () -> SimpleOuter.Empty = SimpleOuter()::Empty
            println(zeroArgumentFactory().value())
            println(originalBox(OriginalB()))
        }
        """
        let input = directory.appendingPathComponent("bound_inner_constructor_reference.kt")
        try source.write(to: input, atomically: true, encoding: .utf8)

        let artifactPath = fromSource ? nil : try Self.buildStdlibArtifact()
        let output = directory.appendingPathComponent("program").path
        let options = CompilerOptions(
            moduleName: "KUU2455BoundInnerConstructorReference",
            inputs: [input.path],
            outputPath: output,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: fromSource,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: !fromSource
        )

        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stdout == "outer:one\nouter:two\n1\nOK\nOK\n")
    }

    @Test(arguments: [true, false], [0, 2])
    func testUnboundInnerConstructorReferenceThroughDefaultAndFreshArtifact(
        useDefaultStdlibLibrary: Bool,
        optimization: Int
    ) throws {
        TestStdlibCache.shared.prepare()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = """
        class Sample(val prefix: String) {
            inner class SS(val text: String) { fun value(): String = prefix + ":" + text }
            class Nested(val text: String)
        }
        class Plain(val text: String)

        fun main() {
            val make: (Sample, String) -> Sample.SS = Sample::SS
            val lambda: (Sample, String) -> Sample.SS = { outer, text -> outer.SS(text) }
            val nested: (String) -> Sample.Nested = Sample::Nested
            val topLevel: (String) -> Plain = ::Plain
            println(make(Sample("outer"), "inner").value())
            println(lambda(Sample("lambda-outer"), "lambda").value())
            println(nested("nested").text)
            println(topLevel("top-level").text)
        }
        """
        let input = directory.appendingPathComponent("inner_constructor_reference.kt")
        try source.write(to: input, atomically: true, encoding: .utf8)

        let artifactPath = useDefaultStdlibLibrary ? nil : try Self.buildStdlibArtifact()
        let output = directory.appendingPathComponent("program").path
        let options = CompilerOptions(
            moduleName: "KUU2343InnerConstructorReference",
            inputs: [input.path],
            outputPath: output,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: useDefaultStdlibLibrary
        )

        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stdout == "outer:inner\nlambda-outer:lambda\nnested\ntop-level\n")
    }
}
