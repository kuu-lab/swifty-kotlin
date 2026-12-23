#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendNameBasedDestructuringTests {
    @Test
    func discardedNamedPropertyIsStillEvaluated() throws {
        try compileAndRunKotlin(
            diffCaseSource("name_based_destructuring_underscore_getter.kt"),
            expectedOutput: "1\n",
            moduleName: "NameBasedDestructuringDiscardedProperty"
        )
    }
}
#endif
