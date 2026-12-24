import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DoBodyScanLeanTests {
    @Test
    func shortDoBodyInLargeFileLeavesFollowingStatements() throws {
        let source = "fun demo() { do println(1) while (true); " + String(repeating: "1;", count: 2100) + " }"
        let (ast, _) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ast.arena.exprs.contains { if case .doWhileExpr = $0 { true } else { false } })
    }

    @Test
    func doWhileWithBracelessBodyParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do println(1) while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }

    @Test
    func doWhileWithBracedBodyUnaffected() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do {
                println(1)
                println(2)
            } while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }

    @Test
    func doWhileMultilineBracelessBodyParses() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            do
                println(1)
            while (true)
        }
        """, includeStdlib: false)
        let hasDoWhile = ast.arena.exprs.contains {
            if case .doWhileExpr = $0 { return true }
            return false
        }
        #expect(hasDoWhile)
    }

    @Test
    func plainWhileLoopUnaffected() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            while (true) {
                println(1)
            }
        }
        """, includeStdlib: false)
        let hasWhile = ast.arena.exprs.contains {
            if case .whileExpr = $0 { return true }
            return false
        }
        #expect(hasWhile)
    }
}

#if canImport(Testing)
@Suite
struct EmptyControlFlowConditionTests {
    @Test
    func rejectsEmptyControlFlowConditionsWithoutCascading() throws {
        let source = """
        val r = if () 1 else 2
        val choice = when () { else -> 1 }
        fun main() {
            if () println(1)
            if () { println(1) } else { println(2) }
            while () println(1)
            do { println(1) } while ()
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == Array(repeating: "KSWIFTK-PARSE-0001", count: 6))
        #expect(errors.allSatisfy { $0.message == "Expected expression." })
    }

    @Test
    func keepsValidControlFlowConditions() throws {
        let source = """
        val result = when { else -> 1 }
        fun main() {
            if (true) println(1)
            while (false) println(1)
            do { println(1) } while (false)
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ForLoopVariableSyntaxTests {
    @Test(arguments: ["var", "val"])
    func declarationModifiersAreRejected(modifier: String) throws {
        let source = "fun main() { for (\(modifier) i in 1..3) {} }"
        let parsed = parse(source)
        let diagnostic = try #require(parsed.diagnostics.diagnostics.first)

        #expect(parsed.diagnostics.diagnostics.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0021")
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "A for-loop variable cannot be declared with 'val' or 'var'.")
        let range = try #require(diagnostic.primaryRange)
        #expect(String(decoding: Array(source.utf8)[range.start.offset ..< range.end.offset], as: UTF8.self) == modifier)
    }

    @Test(arguments: [
        "for (i in 1..3) {}",
        "for (i: Int in 1..3) {}",
    ])
    func implicitAndTypedLoopVariablesRemainValid(loop: String) {
        let parsed = parse("fun main() { \(loop) }")

        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct IfStatementSyntaxTests {
    @Test
    func incompleteElseIfWithoutConditionAndThenBranchIsRejected() {
        let parsed = parse("if (true) { } else if")
        let errors = parsed.diagnostics.diagnostics.filter { $0.severity == .error }

        #expect(errors.map(\.code) == ["KSWIFTK-PARSE-0004", "KSWIFTK-PARSE-0004"])
        #expect(errors.map(\.message) == [
            "Expected parenthesized condition after 'if'.",
            "Expected then branch after 'if' condition.",
        ])
    }

    @Test
    func incompleteElseIfWithoutThenBranchIsRejected() {
        let parsed = parse("if (false) { } else if (true)")
        let errors = parsed.diagnostics.diagnostics.filter { $0.severity == .error }

        #expect(errors.map(\.code) == ["KSWIFTK-PARSE-0004"])
        #expect(errors.map(\.message) == ["Expected then branch after 'if' condition."])
    }

    @Test
    func completeElseIfChainRemainsAccepted() {
        let parsed = parse("if (true) { } else if (false) { } else { }")

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.filter { $0.kind == .ifExpr }.count == 2)
    }
}
#endif
