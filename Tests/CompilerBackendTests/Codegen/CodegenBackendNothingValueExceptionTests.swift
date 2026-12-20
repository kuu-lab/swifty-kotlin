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
}
