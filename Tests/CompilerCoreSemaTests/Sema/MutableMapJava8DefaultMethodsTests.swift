@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct MutableMapJava8DefaultMethodsTests {
    @Test
    func java8DefaultMethodsResolveFromSource() throws {
        let source = try diffCaseSource("kuu_3123_mutable_map_java8_defaults.kt", file: #filePath)
        let ctx = try semaContext(from: source, emit: .kirDump, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func java8ComputeResolvesFromSource() throws {
        let source = try diffCaseSource("kuu_4040_mutable_map_compute.kt", file: #filePath)
        let ctx = try semaContext(from: source, emit: .kirDump, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
