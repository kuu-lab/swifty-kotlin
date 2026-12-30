#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendBug222ObjectToStringTests {
    @Test
    func testObjectCrossingAnyBoundaryKeepsRegisteredHandle() throws {
        let source = """
        object Plain
        object Override {
            override fun toString(): String = "I am Override"
        }
        fun main() {
            val erased: Any = Plain
            val overridden: Any = Override
            println(Plain)
            println(erased)
            println("prefix=$erased")
            println(overridden)
            println("prefix=$overridden")
        }
        """

        let output = try runKotlinOutput(source, moduleName: "Bug222ObjectAnyBoundary")
        let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 6)
        #expect(lines[0].hasPrefix("Plain@"))
        #expect(lines[0] == lines[1])
        #expect(lines[2].hasPrefix("prefix=Plain@"))
        #expect(lines[3] == "I am Override")
        #expect(lines[4] == "prefix=I am Override")
        #expect(!output.contains("\n0\n"))
    }

    @Test
    func testDefaultToStringUsesJvmClassNameAndHashCode() throws {
        let source = """
        private class C {
            override fun hashCode(): Int = 42
        }
        fun main() {
            val named: Any = C()
            println(named.toString())

            val anonymous: Any = object {}
            println(anonymous.toString())

            val transformed: Any = sequenceOf(1, 2).map { it }
            println(transformed.toString())
        }
        """

        let output = try runKotlinOutput(source, moduleName: "KUU3083DefaultObjectToString")
        let lines = output.split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.count == 4, "stdout: \(output)")
        #expect(lines[0] == "C@2a", "stdout: \(output)")
        #expect(hasJvmIdentityShape(lines[1]), "stdout: \(output)")
        #expect(lines[2].hasPrefix("kotlin.sequences.TransformingSequence@"), "stdout: \(output)")
        #expect(hasJvmIdentityShape(lines[2]), "stdout: \(output)")
    }

    @Test
    func testToStringCallPropagatesOverrideException() throws {
        let source = """
        class Bad {
            override fun toString(): String = throw IllegalStateException("boom")
        }
        enum class E { A }
        fun viaAny(x: Any): String = x.toString()
        fun <T> viaGeneric(x: T): String = x.toString()
        fun viaNullable(x: Any?): String? = x?.toString()

        fun probe(block: () -> Any?) {
            val result = try { "returned " + block() } catch (e: IllegalStateException) { "threw " + e.message }
            println(result)
        }

        fun main() {
            probe { viaAny(Bad()) }
            probe { viaGeneric(Bad()) }
            probe { viaNullable(Bad()) }
            probe { viaNullable(null) }
            probe { viaAny(E.A) }
            probe { (E.A as Any).toString() }
        }
        """

        let output = try runKotlinOutput(source, moduleName: "Bug27094ThrowingToString")
        #expect(output.split(separator: "\n").map(String.init) == [
            "threw boom",
            "threw boom",
            "threw boom",
            "returned null",
            "returned A",
            "returned A",
        ], "stdout: \(output)")
    }

    @Test
    func testToStringCallPropagatesThrowableOverrideException() throws {
        let source = """
        class BadError : Throwable() {
            override fun toString(): String = throw IllegalStateException("error")
        }
        fun viaAny(x: Any): String = x.toString()

        fun main() {
            val result = try { "returned " + viaAny(BadError()) } catch (e: IllegalStateException) { "threw " + e.message }
            println(result)
        }
        """

        let output = try runKotlinOutput(source, moduleName: "Bug27094ThrowingThrowableToString")
        #expect(output == "threw error\n", "stdout: \(output)")
    }

    private func hasJvmIdentityShape(_ value: Substring) -> Bool {
        let parts = value.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2
            && !parts[0].isEmpty
            && UInt32(String(parts[1]), radix: 16) != nil
    }

    private func runKotlinOutput(_ source: String, moduleName: String) throws -> String {
        var output = ""
        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { removeTestExecutable(atPath: outputBase) }
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: moduleName,
                emit: .executable,
                outputPath: outputBase
            )
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            output = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
        }
        return output
    }
}
#endif
