#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Testing

@Suite
struct CodegenBackendMutableMapPutIfAbsentTests {
    @Test
    func testPutIfAbsentReferenceReproWithArtifactAtO0() throws {
        try assertReferenceRepro(optimization: .O0, allowDefaultStdlibLibrary: true)
    }

    @Test
    func testPutIfAbsentReferenceReproWithArtifactAtO2() throws {
        try assertReferenceRepro(optimization: .O2, allowDefaultStdlibLibrary: true)
    }

    @Test
    func testPutIfAbsentReferenceReproWithSourceStdlibAtO0() throws {
        try assertReferenceRepro(optimization: .O0, allowDefaultStdlibLibrary: false)
    }

    @Test
    func testPutIfAbsentReferenceReproWithSourceStdlibAtO2() throws {
        try assertReferenceRepro(optimization: .O2, allowDefaultStdlibLibrary: false)
    }

    private func assertReferenceRepro(
        optimization: OptimizationLevel,
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let source = try diffCaseSource("kuu_1860_mutable_map_put_if_absent.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "KUU1860MutableMapPutIfAbsent",
            expected: "null\nold\nnull\nnull=filled,present=old,new=first\n",
            optLevel: optimization,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}
#endif
