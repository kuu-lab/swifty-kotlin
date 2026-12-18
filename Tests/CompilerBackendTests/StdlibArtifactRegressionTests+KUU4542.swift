@testable import CompilerCore
@testable import CompilerBackend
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
