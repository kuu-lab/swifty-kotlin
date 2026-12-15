@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testExceptionMessageThroughSharedStdlibArtifact() throws {

        let source = """
        fun main() {
            try {
                throw IllegalStateException("shared boom")
            } catch (e: IllegalStateException) {
                println("caught: ${e.message}")
            }
        }
        """

        let result = try runStdlibArtifact(source: source)
        let normalizedStdout = result.stdout
            .replacingOccurrences(of: "\r\n", with: "\n")
        #expect(normalizedStdout == "caught: shared boom\n")
    }

    @Test(arguments: [false, true])
    func testThrowableConstructorPropertyOverrides(useArtifact: Bool) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Scripts/diff_cases/throwable_constructor_property_override.kt"
        ), encoding: .utf8)

        let result = try runStdlibArtifact(
            source: source,
            moduleName: "ThrowableConstructorPropertyOverrides",
            useArtifact: useArtifact
        )
        #expect(result.exitCode == 0)
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
        invalid input
        true
        invalid input
        root
        invalid input
        true
        missing field
        true
        invalid input
        root

        """)
    }

    @Test
    func testUserDefinedThrowableSubclassThroughSharedStdlibArtifact() throws {

        let source = """
        class MyEx(msg: String, cause: Throwable? = null) : RuntimeException(msg, cause)
        class MyEx2(msg: String) : Exception(msg)
        class MyEx3 : RuntimeException("fixed")
        open class BaseEx(m: String) : Exception(m)
        class SubEx(m: String) : BaseEx(m)

        fun main() {
            try {
                throw MyEx("boom", IllegalArgumentException("root"))
            } catch (e: MyEx) {
                println("${e.message} / ${e.cause?.message} / ${e.cause is IllegalArgumentException} / $e")
            }
            try {
                throw MyEx2("m2")
            } catch (e: Exception) {
                println("${e.message} / $e")
            }
            try {
                throw MyEx3()
            } catch (e: RuntimeException) {
                println("${e.message} / $e")
            }
            try {
                throw SubEx("sub")
            } catch (e: BaseEx) {
                println("${e.message} / $e / ${e is SubEx}")
            }
            println(RuntimeException("rt").message)
        }
        """

        let result = try runStdlibArtifact(source: source, moduleName: "UserDefinedThrowableArtifact")
        let normalizedStdout = result.stdout
            .replacingOccurrences(of: "\r\n", with: "\n")
        let expectedStdout = [
            "boom / root / true / MyEx: boom",
            "m2 / MyEx2: m2",
            "fixed / MyEx3: fixed",
            "sub / SubEx: sub / true",
            "rt",
        ].joined(separator: "\n") + "\n"
        #expect(normalizedStdout == expectedStdout)
    }

    @Test
    func testResultMemberPropertyGetterSharedPath() throws {

        let source = """
        fun main() {
            val s = runCatching { 10 }
            val f = runCatching { throw RuntimeException("x") }
            println("s.isSuccess=${s.isSuccess} s.isFailure=${s.isFailure}")
            println("f.isSuccess=${f.isSuccess} f.isFailure=${f.isFailure}")
        }
        """

        let result = try runStdlibArtifact(source: source)
        let normalizedStdout = result.stdout
            .replacingOccurrences(of: "\r\n", with: "\n")
        #expect(normalizedStdout == "s.isSuccess=true s.isFailure=false\nf.isSuccess=false f.isFailure=true\n")
    }

    @Test(arguments: [false, true])
    func testResultInlineSuspension(useArtifact: Bool) throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: repoRoot.appendingPathComponent(
            "Scripts/diff_cases/result_inline_suspend.kt"
        ), encoding: .utf8)
        let result = try runStdlibArtifact(
            source: source,
            moduleName: "ResultInlineSuspension",
            useArtifact: useArtifact
        )
        #expect(result.exitCode == 0)
        #expect(result.stdout == "flush\nflush\n7\nsuspended\n7\n14\ntrue\nsuspended\n14\n7\n14\n7\n7\n7\n7\nsuspended\nsuspended\n9\nsuspended\nfinally\n7\n")
    }

    @Test(arguments: [false, true])
    func testResultGetOrDefaultPreservesFallback(useArtifact: Bool) throws {
        let source = """
        fun main() {
            val failed = runCatching { throw IllegalStateException("x") }
            val success = runCatching { 42 }
            println(failed.getOrDefault(-2))
            println(success.getOrDefault(-2))
            println(failed.getOrDefault("fallback"))
            println(runCatching { null }.getOrDefault(-2))
            println(runCatching<Int> { throw IllegalStateException("typed") }.getOrDefault(-3))
            val absent: Result<Nothing>? = null
            val present: Result<Nothing>? = failed
            println(absent?.getOrDefault(-4))
            println(present?.getOrDefault(-4))
        }
        """

        let result = try runStdlibArtifact(
            source: source,
            moduleName: "ResultGetOrDefault",
            useArtifact: useArtifact
        )
        #expect(result.exitCode == 0)
        #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "-2\n42\nfallback\nnull\n-3\nnull\n-4\n")
    }

    @Test
    func testResultConstructorUsesRuntimeSuccessFactory() throws {

        let source = """
        @file:Suppress("INVISIBLE_MEMBER", "INVISIBLE_REFERENCE")

        fun main() {
            val result: Result<Int> = Result(7)
            println(result.isSuccess)
            println(result.getOrThrow())
        }
        """

        let result = try runStdlibArtifact(source: source)
        let normalizedStdout = result.stdout
            .replacingOccurrences(of: "\r\n", with: "\n")
        #expect(normalizedStdout == "true\n7\n")
    }
}
