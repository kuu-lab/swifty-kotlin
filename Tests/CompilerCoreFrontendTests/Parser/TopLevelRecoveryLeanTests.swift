#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {

    @Test
    func extraneousTopLevelBraceRecoversBeforeNextDeclaration() throws {
        let source = "}\nfun after() {}"
        let parsed = parse(source)
        let nodes = parsed.arena.children(of: parsed.root).compactMap { child -> SyntaxNode? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id)
        }
        #expect(nodes.map(\.kind) == [.statement, .funDecl])
        #expect(nodes.first?.range.end.offset == 1)
        #expect(nodes.last?.range.start.offset == 2)
        let diagnostic = try #require(parsed.diagnostics.diagnostics.first)
        #expect(parsed.diagnostics.diagnostics.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0006")
        #expect(diagnostic.message == "Skipped 1 unexpected token(s).")
        #expect(diagnostic.primaryRange == parsed.tokens[0].range)
        #expect(!parsed.arena.tokens.contains { $0.kind == .eof })
    }
}
#endif
