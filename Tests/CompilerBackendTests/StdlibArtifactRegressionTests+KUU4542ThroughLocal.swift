@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension StdlibArtifactRegressionTests {

    @Test
    func testThrowableSubclassToStringDispatch() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = """
        private class NamedThrowable(message: String?) : Throwable(message)
        private class NoArgThrowable : Throwable()
        private class MessageCauseThrowable(message: String?, cause: Throwable?) : Throwable(message, cause)
        private class OverridingThrowable : Throwable("base") {
            override fun toString(): String = "override"
        }

        fun main() {
            val cause = Throwable("cause")
            val messageCause = MessageCauseThrowable("message", cause)
            val noArgAny: Any = NoArgThrowable()
            val messageCauseAny: Any = messageCause
            val overridden: Throwable = OverridingThrowable()
            val overriddenAny: Any = OverridingThrowable()

            println(NamedThrowable("subclass").toString())
            println(noArgAny.toString())
            println(noArgAny is Throwable)
            println(messageCause.toString())
            println(messageCauseAny.toString())
            println(messageCauseAny is Throwable)
            println(messageCause.cause === cause)
            println(overridden.toString())
            println(overriddenAny.toString())
        }
        """

        try assertKotlinExecutableOutput(
            source,
            moduleName: "KUU4542ThrowableSubclassToStringArtifact",
            expected: "NamedThrowable: subclass\nNoArgThrowable\ntrue\nMessageCauseThrowable: message\nMessageCauseThrowable: message\ntrue\ntrue\noverride\noverride\n",
            includeStdlib: false,
            stdlibLibraryPath: artifactPath,
            allowDefaultStdlibLibrary: false
        )
    }
}

extension StdlibArtifactRegressionTests {
    @Test
    func testLocalDelegateCaptureInAnonymousObjectMember() throws {
        let artifactPath = try Self.buildStdlibArtifact()
        let source = try diffCaseSource("local_delegate_object_literal_capture.kt")
        let surfaces: [(name: String, libraryPath: String?)] = [
            ("source", nil),
            ("fresh .kklib", artifactPath),
        ]
        let expected = "OK\n42\n14\n9|0->9;\nLC\n11\n"

        for surface in surfaces {
            do {
                let optLevel = TestOptimization.defaultLevel
                try withTemporaryFile(contents: source) { inputPath in
                    let outputPath = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString).path
                    let context = try runCodegenPipeline(
                        inputPath: inputPath,
                        moduleName: "LocalDelegateObjectLiteralCapture",
                        outputPath: outputPath,
                        optLevel: optLevel,
                        allowDefaultStdlibLibrary: false,
                        stdlibLibraryPath: surface.libraryPath
                    )
                    let route = "\(surface.name), \(optLevel)"
                    try assertNoDiagnosticErrors(context)
                    try LinkPhase().run(context)
                    let result = try CommandRunner.run(executable: outputPath, arguments: [])
                    #expect(result.exitCode == 0, "\(route): \(result.stderr)")
                    #expect(result.stderr.isEmpty, "\(route): \(result.stderr)")
                    #expect(result.stdout == expected, "\(route): \(String(reflecting: result.stdout))")
                }
            }
        }
    }
}
