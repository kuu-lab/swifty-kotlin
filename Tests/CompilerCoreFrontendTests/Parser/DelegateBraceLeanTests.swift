@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("by if (ready(nested()))", true, true), ("by object", true, false),
        ("by object : First, Second", true, false), ("by object {}", false, true),
        ("by run(nested())", false, true), ("by try", true, true),
        ("by try {} catch (e: E)", true, true), ("by factory(), Next", false, true),
        ("run(if (ready))", false, true),
    ])
    func delegateBraceOwnershipAfterPrefix(source: String, delegate: Bool, commaEndsEntry: Bool) {
        let lexed = lex(source)
        var tracker = LeanParser.DelegateExpressionBraceTracker(diagnostics: lexed.diagnostics)
        var depth = KotlinParser.BracketDepth()
        for token in lexed.tokens.dropLast() {
            tracker.note(token.kind, atTopLevel: depth.isTopLevel)
            depth.track(token.kind)
        }
        #expect(tracker.braceContinuesDelegateExpression() == delegate)
        #expect(tracker.commaEndsSupertypeEntry == commaEndsEntry)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        "if (ready) { first } else { second }",
        "object : I {}",
        "run(implementation)",
    ])
    func delegateBraceOwnershipPreservesClassMembers(expression: String) throws {
        let (ast, context) = try buildASTModule(from: "class Box : I by \(expression) { fun member() = 1 }",
                                               includeStdlib: false)
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let entry = try #require(box.superTypeEntries.first)
        let delegate = try #require(entry.delegateExpression)
        #expect(box.memberFunctions.count == 1)
        switch ast.arena.expr(delegate) {
        case .ifExpr: #expect(expression.hasPrefix("if "))
        case .objectLiteral: #expect(expression.hasPrefix("object "))
        case .call: #expect(expression.hasPrefix("run("))
        default: Issue.record("Expected the delegate expression to remain in the class header")
        }
    }
}
