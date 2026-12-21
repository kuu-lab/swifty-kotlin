#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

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
