#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
