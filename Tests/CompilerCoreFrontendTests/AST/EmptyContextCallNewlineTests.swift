@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct EmptyContextCallNewlineTests {
    @Test(arguments: [
        ("context()", false),
        ("val f = context()", false),
        ("obj.context()", false),
        ("obj?.context()", false),
        ("context(a: String)", true),
        ("val f = context(a: String)", true),
    ])
    func statementContinuationKeepsOnlyNonemptyContextPrefix(previous: String, continued: Bool) {
        let previousTokens = lex(previous).tokens.dropLast()
        let nextTokens = lex("fun(): String = \"ignored\"").tokens.dropLast()
        #expect(BuildASTPhase.isContinuationBoundary(previousTail: previousTokens, nextHead: nextTokens) == continued)
    }

    @Test(arguments: [
        ("context()", false),
        ("val f = context()", true),
        ("obj.context()", false),
        ("val f = obj.context()", true),
        ("Names.context()", false),
        ("val f = Names.context()", true),
        ("val f = context();", true),
    ])
    func ordinaryCallAndAnonymousFunctionKeepSeparateASTStatements(call: String, initializer: Bool) throws {
        let source = """
        fun context(): String = "ordinary"
        fun main() {
            \(call)
            fun(): String = "ignored"
        }
        """
        let parsed = parse(source)
        #expect(!parsed.diagnostics.hasError)
        let blockIndex = try #require(parsed.arena.nodes.firstIndex { $0.kind == .block })
        let children = parsed.arena.children(of: NodeID(rawValue: Int32(blockIndex))).compactMap { child -> SyntaxKind? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id).kind
        }
        #expect(children.count == 2)

        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let main = try #require(firstFunDecl(named: "main", in: ast, interner: context.interner))
        guard case let .block(statements, _) = main.body, statements.count == 2 else {
            Issue.record("Expected two separate statements")
            return
        }
        let callID: ExprID
        if initializer {
            guard case let .localDecl(_, _, _, value?, _, _, _) = ast.arena.expr(statements[0]) else {
                Issue.record("Expected ordinary local initializer")
                return
            }
            callID = value
        } else {
            callID = statements[0]
        }
        switch ast.arena.expr(callID) {
        case let .call(callee, _, arguments, _):
            guard case let .nameRef(name, _) = ast.arena.expr(callee) else {
                Issue.record("Expected ordinary named call")
                return
            }
            #expect(context.interner.resolve(name) == "context")
            #expect(arguments.isEmpty)
        case let .memberCall(_, name, _, arguments, _):
            #expect(context.interner.resolve(name) == "context")
            #expect(arguments.isEmpty)
        default:
            Issue.record("Expected ordinary context() call")
        }
        #expect(ast.arena.snapshot().anonymousFunctionExpressions.contains(statements[1]))
    }

    @Test
    func expressionOwnedBlockSplitsOrdinaryEmptyCallAtNewline() {
        let lexed = lex("val f = context()\nfun(): String = \"ignored\"")
        let tokens = Array(lexed.tokens.dropLast())
        let bodyDiagnostics = DiagnosticEngine()
        let blockDiagnostics = DiagnosticEngine()
        let groups = BuildASTPhase(diagnostics: bodyDiagnostics).splitTokensIntoStatements(tokens)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: tokens[...], interner: lexed.interner,
            astArena: ASTArena(), diagnostics: blockDiagnostics
        )
        let ranges = parser.splitBlockTokensIntoStatementRanges(tokens)
        #expect(groups.count == 2)
        #expect(ranges.count == 2)
        #expect(groups.map { $0.map(\.range) } == ranges.map { tokens[$0.0 ..< $0.1].map(\.range) })
        #expect(bodyDiagnostics.diagnostics.isEmpty)
        #expect(blockDiagnostics.diagnostics.isEmpty)
    }
}
