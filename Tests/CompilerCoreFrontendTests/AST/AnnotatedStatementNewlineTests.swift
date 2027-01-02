@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AnnotatedStatementNewlineTests {
    @Test(arguments: [
        "ready = true", "job()", "jobs.first().join()", "jobs[0]", "val a = jobs", "jobs",
        "run job@ { return@job }", "run { return@run }",
    ])
    func annotationOnItsOwnLineStaysOnTheNextStatementInABlock(previous: String) throws {
        let source = """
        fun main() {
            while (true) {
                \(previous)
                @Suppress("UNCHECKED_CAST")
                collect()
            }
        }
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let annotated = Array(ast.arena.annotatedExpressions)
        #expect(annotated.count == 1)
        let entry = try #require(annotated.first)
        #expect(entry.value.map(\.name) == ["Suppress"])
        guard case let .call(callee, _, _, _) = ast.arena.expr(entry.key),
              case let .nameRef(name, _) = ast.arena.expr(callee) else {
            Issue.record("Expected the annotation on the collect() call")
            return
        }
        #expect(context.interner.resolve(name) == "collect")
    }

    @Test(arguments: [
        ("@Suppress(\"X\")", true),
        ("job()\n@Suppress(\"X\")", true),
        ("jobs\n@Suppress(\"X\")", true),
        ("job() @Suppress(\"X\")", false),
        ("return@job", false),
        ("this@Job", false),
    ])
    func onlyAnAtSignOnItsOwnLineStartsAnAnnotationAfterAnExpression(previous: String, continued: Bool) {
        let previousTokens = lex(previous).tokens.dropLast()
        let nextTokens = lex("collect()").tokens.dropLast()
        #expect(BuildASTPhase.isContinuationBoundary(previousTail: previousTokens, nextHead: nextTokens) == continued)
    }
}
