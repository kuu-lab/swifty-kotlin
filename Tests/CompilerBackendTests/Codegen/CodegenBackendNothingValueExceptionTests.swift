@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendNothingValueExceptionTests {

    @Test
    func nothingResultExceptionIsCatchableAsException() throws {
        let source = try diffCaseSource("kuu2915_kotlin_nothing_value_exception_catch.kt", file: #filePath)
        try assertKotlinExecutableOutput(
            source,
            moduleName: "NothingValueExceptionCatch",
            expected: "KotlinNothingValueException\n",
            expectEmptyStderr: true
        )
    }

    @Test
    func definitelyNullNullAssertionThrowsNullPointerException() throws {
        let source = try diffCaseSource("kuu4593_definitely_null_assertion_npe.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "DefinitelyNullNullAssertion",
            expected: "npe\n"
        )
    }

    @Test
    func definitelyNullNullAssertionMemberAccessThrowsNullPointerException() throws {
        let source = try diffCaseSource("kuu4593_definitely_null_assertion_member.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "DefinitelyNullNullAssertionMember",
            expected: "prop-npe\nsize-npe\nfun-npe\n"
        )
    }
}
