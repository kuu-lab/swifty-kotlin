#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing

extension BundledStdlibExecutionTests {
    @Test
    func indexedIntegerArraysWrapAtTheirDeclaredWidth() throws {
        let source = try diffCaseSource("kuu_3096_indexed_integer_array_overflow.kt", file: #filePath)
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            source,
            expectedOutput: "OK\n",
            moduleName: "KUU3096IndexedIntegerArrayOverflow",
            allowDefaultStdlibLibrary: true,
            optLevel: .O0
        )
    }
}
#endif
