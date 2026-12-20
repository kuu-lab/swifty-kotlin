#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import TestStdlibCache
import Testing

@Suite(.serialized)
struct ValueClassGenericBoxingTests {
    @Test
    func genericValueClassBoxesSurviveErasedBoundaries() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3624_generic_value_class_boxing.kt", file: #filePath),
            expectedOutput: "OK\n",
            moduleName: "KUU3624GenericValueClassBoxing",
            allowDefaultStdlibLibrary: true
        )
    }
}
#endif
