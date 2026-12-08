@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeForEachNonLocalReturnTests {
    @Test
    func rangeAndProgressionForEachAllowNonLocalReturn() throws {
        let source = try diffCaseSource("int_range_foreach_non_local_return.kt", file: #filePath)
        let ctx = try semaContext(from: source)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
