#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension NewlineOperatorTests {
    @Test(arguments: [
        "val n = 1\n+ 2\nn",
        "val v = f(\n1,\n2)\nval b = v\n as Any\nb",
        "x = 1 +\n2\nf(\n3,\n4)\nvalue",
    ])
    func bodyAndLambdaSplitsRetainNewlineBoundaries(source: String) {
        let expectedStarts: [Int] = if source.hasPrefix("val n") {
            [0, 10, 14]
        } else if source.hasPrefix("val v") {
            [0, 17, 35]
        } else {
            [0, 10, 19]
        }
        let lexed = lex(source)
        let tokens = Array(lexed.tokens.dropLast())
        let bodyDiagnostics = DiagnosticEngine()
        let blockDiagnostics = DiagnosticEngine()
        let groups = BuildASTPhase(diagnostics: bodyDiagnostics).splitTokensIntoStatements(tokens)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens[...], interner: lexed.interner,
            astArena: ASTArena(), diagnostics: blockDiagnostics
        )
        let ranges = parser.splitBlockTokensIntoStatementRanges(tokens)
        let bodyStarts = groups.compactMap { $0.first?.range.start.offset }
        let blockStarts = ranges.map { tokens[$0.0].range.start.offset }
        #expect(bodyStarts == expectedStarts)
        #expect(blockStarts == expectedStarts)
        #expect(groups.map { $0.map(\.range) } == ranges.map { tokens[$0.0 ..< $0.1].map(\.range) })
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(bodyDiagnostics.diagnostics.isEmpty)
        #expect(blockDiagnostics.diagnostics.isEmpty)
    }
}
#endif
