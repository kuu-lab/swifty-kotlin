#if canImport(Testing)
import Foundation
import Testing

extension WasmLibraryBodyImportTests {
    @Test
    func enumEntryResultAndInitializedPropertySurviveWasmLibraryImport() throws {
        let source = """
            package sample

            enum class Shade { LIGHT, DARK }
            private fun seed(): String = "marked"
            private val marker = seed()
            private fun initialIndex(): Int = 1
            private val index = initialIndex()
            fun selected(): Shade = select(index)
            fun select(index: Int): Shade = Shade.entries[index]
            fun readMarker(): String = marker
            """
        let entry = """
            fun main() {
                if (readMarker() != "marked") null!!
                if (select(0).ordinal != 0) null!!
                if (select(1).ordinal != 1) null!!
                if (selected().name != "DARK") null!!
            }
            """
        let libraryPath = try compileWasmLibrary(moduleName: "ShadeLib", source: source)
        defer { try? FileManager.default.removeItem(atPath: libraryPath) }
        let local = try compileWasmConsumer(moduleName: "LocalShade", source: source + "\n" + entry)
        let imported = try compileWasmConsumer(
            moduleName: "ImportedShade",
            source: """
                import sample.select
                import sample.selected
                import sample.readMarker

                \(entry)
                """,
            libraryPath: libraryPath
        )
        let runner = WasmCodegenTests()
        for wasm in [local, imported] {
            #expect(wasm.range(of: Data("$stub___enum_static_init_Shade".utf8)) == nil)
            if let run = try runner.runUnderNode(Array(wasm)) {
                #expect(run.status == 0, Comment(rawValue: run.stderr))
            }
        }
    }
}
#endif
