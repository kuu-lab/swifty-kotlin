@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ObjectLiteralMemberHeadTests {
    @Test(arguments: ["", "@Mark ", "@Mark private "])
    func companionDiagnosticUsesHeadTokenRange(_ prefix: String) throws {
        let lexed = lex("object { \(prefix)companion object C {} }")
        let tokens = lexed.tokens.dropLast()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        let companion = try #require(tokens.first { $0.kind == .keyword(.companion) })
        let diagnostics = lexed.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0401"
                && $0.message == "modifier 'companion' is not applicable inside 'local class'."
        }
        #expect(diagnostics.count == 1)
        #expect(diagnostics.first?.primaryRange == companion.range)
    }

    @Test
    func annotatedNestedClassRemainsAClass() throws {
        let lexed = lex("object { @Mark class Kept {} }")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner, astArena: arena,
            diagnostics: lexed.diagnostics
        )
        let expression = try #require(parser.parse())
        guard case let .objectLiteral(_, declID?, _)? = arena.expr(expression),
              case let .objectDecl(declaration)? = arena.decl(declID)
        else {
            Issue.record("Expected object literal declaration")
            return
        }
        let nestedID = try #require(declaration.nestedClasses.first)
        guard case let .classDecl(nested)? = arena.decl(nestedID) else {
            Issue.record("Expected nested class declaration")
            return
        }
        #expect(declaration.nestedClasses.count == 1)
        #expect(lexed.interner.resolve(nested.name) == "Kept")
        #expect(nested.annotations.count == 1)
    }
}
