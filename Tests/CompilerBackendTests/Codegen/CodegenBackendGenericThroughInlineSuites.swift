#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendImplicitExceptionCatchTests {

    @Test
    func testNonNullAssertionsUseCatchableNPEChannel() throws {
        let source = try diffCaseSource("kuu995_non_null_assertion_catch.kt")
        try assertKotlinOutput(
            source,
            moduleName: "NonNullAssertionCatch",
            expected:
                """
                NPE caught
                E caught: true
                T caught: true
                Int NPE caught
                String function caught
                Int function caught
                inner finally
                outer NPE caught
                outer finally
                ok
                42
                end
                """ + "\n",
            allowDefaultStdlibLibrary: true
        )
    }
}

struct CodegenBackendInlineCalleeInstructionFactsTests {
    @Test
    func multiBranchConditionalAndLabeledReturnsExecute() throws {
        try assertKotlinOutput(
            """
            inline fun use(block: () -> Int): Int = block()
            fun choose(flag: Boolean): Int {
                return use chooser@{
                    var localResult = 0
                    if (flag) {
                        localResult = 11
                        return@chooser localResult
                    } else {
                        localResult = 12
                    }
                    if (localResult == 12) return@chooser 13
                    localResult
                }
            }
            fun escape(flag: Boolean): Int {
                return use {
                    if (flag) return 71
                    72
                }
            }
            fun main() {
                println(choose(true))
                println(choose(false))
                println(escape(true))
                println(escape(false))
            }
            """,
            moduleName: "InlineCalleeInstructionFacts",
            expected: "11\n13\n71\n72\n"
        )
    }
}
#endif
