#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ValueKeywordExpressionBodyTests {
    @Test
    func bareValueInExpressionBodyPreservesNextFunctionBody() throws {
        let ctx = try semaContext(from: KotlinSourceFixtures.valueKeywordExpressionBody)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
    }

    @Test
    func bareValueAfterAssignmentNewlinePreservesNextFunctionBody() throws {
        let ctx = try semaContext(from: KotlinSourceFixtures.valueKeywordExpressionBodyAfterAssignmentNewline)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.isEmpty)
    }
}
#endif
