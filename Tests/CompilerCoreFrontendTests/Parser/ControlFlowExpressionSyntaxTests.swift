import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DoBodyScanLeanTests {
    @Test
    func typedDoBodyScanRetainsEmptyAndStopCount() {
        let cases: [([UInt64], UInt64)] = [
            ([], 0), ([0, 8], 1), ([0, 0], 2), ([8, 0], 2),
            ([32, 0], 0), ([0, 32], 1), ([0, 192], 1), ([192, 0], 2),
            ([0, 64], 2), ([0, 16, 0], 2), ([1, 16, 2, 0], 4),
            ([5, 8, 6, 8], 3), ([0, 5, 8], 3),
        ]
        for (tokens, expected) in cases {
            #expect(LeanParser.doBodyScan(tokens: tokens) == expected)
        }
    }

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

#if canImport(Testing)
@Suite
struct TryExpressionSyntaxTests {
    @Test
    func leanHandlerDecisionMatchesTokenClasses() {
        for current in UInt64(0)...3 {
            for next in UInt64(0)...3 {
                #expect(LeanParser.tryHandlerDecide(current: current, next: next) == ((current == 1 || current == 2) && next != 3))
            }
        }
    }

    @Test(arguments: [
        "fun main() { println(try { 5 }) }",
        "fun main() { try { println(\"t\") } }",
        "fun main() { println(try { \"s\" as? Int } .let { it }) }",
        "fun main() { val value = try { 5 } }",
        "val value = try { 5 }",
        "fun value() = try { 5 }",
        "fun main() { val f = { try { 5 } } }",
        "fun main() { try { try { 5 } } finally { } }",
    ])
    func missingHandlerReportsOnce(_ source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0016" }
        #expect(errors.count == 1)
        let error = try #require(errors.first)
        #expect(error.severity == .error)
        #expect(error.message == "Expected 'catch' or 'finally' after 'try' block.")
        let range = try #require(error.primaryRange)
        #expect(String(decoding: Array(source.utf8)[range.start.offset ..< range.end.offset], as: UTF8.self) == "try")
    }

    @Test(arguments: [
        "try { 5 } catch (e: Exception) { 6 }",
        "try { 5 } finally { }",
        "try { 5 } catch (e: Exception) { 6 } finally { }",
        "try { 5 }\ncatch (e: Exception) { 6 }\ncatch (e: Throwable) { 7 }",
        "try { 5 }\nfinally { }",
        "(try { 5 } finally { }).let { it }",
    ])
    func validHandlersRemainAccepted(_ expression: String) throws {
        let ctx = makeContextFromSource("fun main() { println(\(expression)) }", includeStdlib: false)
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        #expect(ast.arena.exprs.contains { if case .tryExpr = $0 { true } else { false } })
    }

    @Test
    func syntaxRecoveryPreservesFollowingDeclaration() {
        let source = "try { 5 }\nfun after() = 7"
        let parsed = parse(source)
        #expect(parsed.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0016" }.count == 1)
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == 1)
    }
}

@Suite
struct BareThrowTests {
    @Test
    func rejectsThrowWithoutExpression() throws {
        let ctx = makeContextFromSource("fun main() { throw }", includeStdlib: false)
        try runFrontend(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-PARSE-0001"])
    }

    @Test
    func keepsThrowWithExpression() throws {
        let ctx = makeContextFromSource("fun main() { throw IllegalStateException(\"x\") }", includeStdlib: false)
        try runFrontend(ctx)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
#endif

#if canImport(Testing)
@Suite
struct WhenConditionMultilineOperatorTests {
    @Test
    func disjunctionChainAcrossNewlinesParsesAsOneCondition() throws {
        let parsed = parse("""
        fun choose(flag: Int): Int = when {
            flag == 1 ||
                flag == 2 ||
                flag == 3 ||
                flag == 4 -> 10
            else -> 0
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }

    @Test
    func isTypeConditionSurvivesNewlineAfterTypeArgumentList() throws {
        let parsed = parse("""
        fun pick(x: Any): Int = when (x) {
            is List<Int>
                -> 1
            else -> 0
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }
}

@Suite
struct WhenElseBranchPositionTests {
    @Test
    func rejectsBranchesAfterElseInExpressionAndStatementForms() throws {
        let source = """
        fun subjectExpression(value: Int): Int = when (value) { else -> 1; 1 -> 2 }
        fun subjectlessExpression(): Int = when { else -> 1; true -> 2 }
        fun statement(value: Int) {
            when (value) { else -> println(1); 1 -> println(2) }
        }
        fun repeatedElse(): Int = when (1) { else -> 1; else -> 2 }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        let elsePositionErrors = errors.filter { $0.code == "KSWIFTK-PARSE-0027" }
        #expect(elsePositionErrors.count == 4, "Got: \(errors)")
        #expect(elsePositionErrors.allSatisfy {
            $0.message == "The 'else' branch must be the last branch in a 'when' expression."
        })
    }

    @Test
    func acceptsElseAsTheFinalWhenBranch() throws {
        let source = """
        fun subjectExpression(value: Int): Int = when (value) { 1 -> 2; else -> 1 }
        fun subjectlessExpression(): Int = when { true -> 2; else -> 1 }
        fun statement(value: Int) {
            when (value) { 1 -> println(2); else -> println(1) }
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct WhenInfixDeclarationBoundaryTests {
    struct TestCase: CustomTestStringConvertible {
        let member: Bool
        let following: String
        let expectedFunCount: Int
        let expectedClassCount: Int
        let expectedPropertyCount: Int

        var testDescription: String {
            "member=\(member), following='\(following)'"
        }
    }

    private static let testCases: [TestCase] = [
        TestCase(member: false, following: "fun after() = 4", expectedFunCount: 2, expectedClassCount: 0, expectedPropertyCount: 0),
        TestCase(member: false, following: "class After", expectedFunCount: 1, expectedClassCount: 1, expectedPropertyCount: 0),
        TestCase(member: false, following: "val after = 4", expectedFunCount: 1, expectedClassCount: 0, expectedPropertyCount: 1),
        TestCase(member: true, following: "fun after() = 4", expectedFunCount: 2, expectedClassCount: 1, expectedPropertyCount: 0),
        TestCase(member: true, following: "class After", expectedFunCount: 1, expectedClassCount: 2, expectedPropertyCount: 0),
        TestCase(member: true, following: "val after = 4", expectedFunCount: 1, expectedClassCount: 1, expectedPropertyCount: 1),
    ]

    @Test(arguments: testCases)
    func whenInfixKeepsItsSuffixAndFollowingDeclaration(testCase: TestCase) throws {
        let prefix = testCase.member ? "class Demo {\nprivate " : ""
        let function = """
        fun choose(flag: Boolean): Pair<Int, Int> = when (flag) {
            true -> 1
            false -> 2
        } to 3
        """
        let source = prefix + function + "\n" + testCase.following + (testCase.member ? "\n}" : "")
        let parsed = parse(source)
        let choose = try #require(parsed.arena.nodes.first { $0.kind == .funDecl })

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(choose.range.end.offset == prefix.utf8.count + function.utf8.count)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == testCase.expectedFunCount)
        #expect(parsed.arena.nodes.count { $0.kind == .classDecl } == testCase.expectedClassCount)
        #expect(parsed.arena.nodes.count { $0.kind == .propertyDecl } == testCase.expectedPropertyCount)
    }
}

@Suite
struct WhenInitializerLambdaSemicolonTests {
    @Test
    func semicolonInsideBranchLambdaOfPropertyInitializerWhen() throws {
        let parsed = parse("""
        fun main() {
            var calls = ""
            val r = when (1) {
                0 -> run { calls += "x"; 1 }
                1 -> run { calls += "y"; 2 }
                else -> 3
            }
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 3)
    }

    @Test
    func semicolonInsideBranchLambdaOfSubjectlessPropertyInitializerWhen() throws {
        let parsed = parse("""
        fun main() {
            var calls = ""
            val r = when {
                calls.isEmpty() -> run { calls = "x"; 1 }
                else -> 3
            }
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }

    @Test
    func semicolonInsideBranchLambdaOfFunctionBodyWhen() throws {
        let parsed = parse("""
        fun g(b: () -> Unit) {}
        fun h(x: Int) {}
        fun f() = when {
            true -> g { h(1); h(2) }
            else -> {}
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }

    @Test
    func semicolonInsideBranchAndElseLambdasOfFunctionBodyWhen() throws {
        let parsed = parse("""
        fun g(b: () -> Unit) {}
        fun h(x: Int) {}
        fun f(x: Int) = when (x) {
            1 -> g { h(1); h(2) }
            else -> g { h(3); h(4) }
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }

    @Test
    func semicolonInsideBranchLambdaOfBlockStatementWhen() throws {
        let parsed = parse("""
        fun g(b: () -> Unit) {}
        fun h(x: Int) {}
        fun f() {
            when {
                true -> g { h(1); h(2) }
                else -> g { h(3); h(4) }
            }
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .whenEntry } == 2)
    }
}
#endif
