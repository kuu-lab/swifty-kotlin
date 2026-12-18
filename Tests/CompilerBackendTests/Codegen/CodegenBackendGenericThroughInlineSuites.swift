#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendGenericNullableCastTests {
    @Test
    func erasedGenericResultsCheckNullablePrimitiveAndReferenceClaims() throws {
        let source = try diffCaseSource("kuu_3171_nullable_generic_as_cast.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "GenericNullableAsCast",
            expected: "marker\nOK\n42\n"
        )
    }

    @Test
    func nullAsUnboundedTypeParameterCrossesErasedClaimAsNull() throws {
        let source = try diffCaseSource("null_as_generic_type_parameter.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "NullAsGenericTypeParameter",
            expected: "int:OK\nstr:OK\nbounded:NPE\niface:NPE\n"
        )
    }
}

@Suite
struct CodegenBackendImplicitExceptionCatchTests {

    @Test(arguments: [true, false])
    func testNonNullAssertionsUseCatchableNPEChannel(allowDefaultStdlibLibrary: Bool) throws {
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
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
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
