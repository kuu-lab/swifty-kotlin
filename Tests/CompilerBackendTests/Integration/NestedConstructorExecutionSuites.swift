@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct InheritedNestedClassConstructorExecutionTests {
    private let expectedOutput = "31\n"

    @Test
    func sourceModeAllowsUnqualifiedInheritedNestedConstructors() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = directory.appendingPathComponent("source.kt").path
        try sourceModeProgram.write(toFile: source, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("source-program").path
        let result = try compile(
            input: source,
            moduleName: "InheritedNestedSourceO0",
            output: output,
            emit: .executable,
            stdlib: nil
        )
        try assertCompilationSucceeded(result, context: "source-mode O0")
        try assertOutput(of: output)
    }

    @Test
    func freshLibraryAllowsSubclassAndRejectsUnrelatedProtectedCall() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        // Pin the prepared stdlib artifact explicitly for both modules. Supplying
        // this path disables source injection and the default-artifact fallback.
        let stdlib = try testStdlibArtifactPath()
        let producer = directory.appendingPathComponent("producer.kt").path
        try producerSource.write(toFile: producer, atomically: true, encoding: .utf8)
        let libraryBase = directory.appendingPathComponent("InheritedNestedApi").path
        let libraryResult = try compile(
            input: producer,
            moduleName: "InheritedNestedApiO0",
            output: libraryBase,
            emit: .library,
            stdlib: stdlib
        )
        try assertCompilationSucceeded(libraryResult, context: "producer O0")
        let library = libraryBase + ".kklib"
        #expect(FileManager.default.fileExists(atPath: library))

        let consumer = directory.appendingPathComponent("consumer.kt").path
        try consumerSource.write(toFile: consumer, atomically: true, encoding: .utf8)
        let consumerOutput = directory.appendingPathComponent("consumer").path
        let consumerResult = try compile(
            input: consumer,
            moduleName: "InheritedNestedConsumerO0",
            output: consumerOutput,
            emit: .executable,
            stdlib: stdlib,
            searchPaths: [library]
        )
        try assertCompilationSucceeded(consumerResult, context: "consumer O0")
        try assertOutput(of: consumerOutput)

        let unrelated = directory.appendingPathComponent("unrelated.kt").path
        try unrelatedConsumerSource.write(toFile: unrelated, atomically: true, encoding: .utf8)
        let rejected = try compile(
            input: unrelated,
            moduleName: "UnrelatedNestedConsumerO0",
            output: directory.appendingPathComponent("unrelated").path,
            emit: .library,
            stdlib: stdlib,
            searchPaths: [library]
        )
        #expect(rejected.exitCode != 0, "An unrelated class must not call the protected nested constructor")
        #expect(rejected.diagnostics.contains {
            $0.severity == .error
                && ($0.code == "KSWIFTK-SEMA-0023" || $0.code == "KSWIFTK-SEMA-0041")
                && $0.message.contains("ProtectedNode")
        }, "Expected a protected/unresolved diagnostic for ProtectedNode, got: \(rejected.diagnostics)")
    }

    private var producerSource: String {
        """
        package fixture

        open class TreeBuilder {
            class PublicNode(val value: Int)
            protected class ProtectedNode(val value: Int)
        }
        """
    }

    private var consumerSource: String {
        """
        package consumer
        import fixture.TreeBuilder

        class Child : TreeBuilder() {
            fun value(): Int = ProtectedNode(7).value + PublicNode(11).value + TreeBuilder.PublicNode(13).value
        }

        fun main() {
            println(Child().value())
        }
        """
    }

    private var unrelatedConsumerSource: String {
        """
        package consumer
        import fixture.TreeBuilder

        class Unrelated {
            fun failIfVisible(): Int = ProtectedNode(1).value
        }
        """
    }

    private var sourceModeProgram: String {
        """
        package fixture

        open class TreeBuilder {
            class PublicNode(val value: Int)
            protected class ProtectedNode(val value: Int)
        }

        class Child : TreeBuilder() {
            fun value(): Int = ProtectedNode(7).value + PublicNode(11).value + TreeBuilder.PublicNode(13).value
        }

        fun main() {
            println(Child().value())
        }
        """
    }

    private func compile(
        input: String,
        moduleName: String,
        output: String,
        emit: EmitMode,
        stdlib: String?,
        searchPaths: [String] = []
    ) throws -> (exitCode: Int, diagnostics: [Diagnostic]) {
        let options = CompilerOptions(
            moduleName: moduleName,
            inputs: [input],
            outputPath: output,
            emit: emit,
            searchPaths: searchPaths,
            target: defaultTargetTriple(),
            optLevel: .O0,
            includeStdlib: true,
            stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: false
        )
        return makeTestDriver().runForTesting(options: options)
    }

    private func assertOutput(of executable: String) throws {
        let result = try CommandRunner.run(executable: executable, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expectedOutput)
    }
}

@Suite(.serialized)
struct InnerTypeAliasConstructorExecutionTests {
    private let expectedOutput = "OK\ndirect\ngeneric\nalias2\nalias3\ncallable\ntop-level\n"

    @Test
    func sourceStdlibResolvesInnerTypeAliasConstructors() throws {
        try compileAndRun(optimization: 0, stdlib: nil)
    }

    @Test
    func freshKklibResolvesInnerTypeAliasConstructors() throws {
        try compileAndRun(
            optimization: 0,
            stdlib: try StdlibArtifactRegressionTests.buildStdlibArtifact()
        )
    }

    private func compileAndRun(optimization: Int, stdlib: String?) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let sourcePath = directory.appendingPathComponent("inner_typealias_constructor.kt")
        try source.write(to: sourcePath, atomically: true, encoding: .utf8)
        let outputPath = directory.appendingPathComponent("program").path
        let level = try #require(OptimizationLevel(rawValue: optimization))
        let options = CompilerOptions(
            moduleName: "KUU2206InnerTypeAliasO\(optimization)",
            inputs: [sourcePath.path],
            outputPath: outputPath,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: level,
            includeStdlib: stdlib == nil,
            stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: false
        )

        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let result = try CommandRunner.run(executable: outputPath, arguments: [])
        #expect(result.exitCode == 0, "Execution stderr: \(result.stderr)")
        #expect(result.stdout == expectedOutput)
    }

    private let source = """
    class Outer { inner class Child(val value: String) }
    typealias ChildAlias = Outer.Child

    class Foo<T> {
        inner class Inner(val p: String)
        inner class Inner2<T2>(val p: String)
    }
    typealias InnerAlias<K> = Foo<K>.Inner
    typealias InnerAlias2<K, K2> = Foo<K>.Inner2<K2>
    typealias InnerAlias3<K, K2> = Foo<K2>.Inner2<K>

    class Plain(val value: String)
    typealias PlainAlias = Plain

    fun main() {
        val outer = Outer()
        println(outer.ChildAlias("OK").value)
        println(outer.Child("direct").value)

        val foo = Foo<String>()
        println(foo.InnerAlias("generic").p)
        println(foo.InnerAlias2<String, Int>("alias2").p)
        println(foo.InnerAlias3<Int, String>("alias3").p)
        val make = Foo<String>::InnerAlias
        println(make(foo, "callable").p)

        println(PlainAlias("top-level").value)
    }
    """
}
