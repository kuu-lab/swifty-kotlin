@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
import Foundation

@Suite
struct WhenBranchHeaderLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }

    @Test
    func whenBranchesParseWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                2 -> println(2)
                else -> println(3)
            }
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func guardedElseWhenBranchParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else if x > 0 -> println(2)
                else -> println(3)
            }
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func multilineGuardedElseParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else if
                    x > 0 -> println(2)
                else -> println(3)
            }
        }
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

#if canImport(Testing)
@Suite
struct WhenAsCastParsingTests {
    @Test
    func parsesDirectWhenExpressionAsTailCast() throws {
        let lexed = lex("when (x) { is Int -> x; else -> x } as T")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: arena,
            diagnostics: lexed.diagnostics
        )

        let expression = try #require(parser.parse())
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        guard case let .asCast(operand, _, _, _) = arena.expr(expression),
              case .whenExpr = arena.expr(operand)
        else {
            Issue.record("Expected the direct expression to cast the complete when expression")
            return
        }
    }

    @Test(arguments: ["as", "as?"], [" ", "\n    "])
    func castsTheCompleteWhenExpressionAtFunctionBodyTail(
        castOperator: String,
        separator: String
    ) throws {
        let (ast, ctx) = try buildASTModule(
            from: "fun <T> f(x: T): T = when (x) { is Int -> x; else -> x }\(separator)\(castOperator) T",
            includeStdlib: false
        )

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "f", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .asCast(operand, _, isSafe, _) = ast.arena.expr(body),
              case let .whenExpr(_, branches, elseExpr, _) = ast.arena.expr(operand)
        else {
            Issue.record("Expected the function body to cast the complete when expression")
            return
        }
        #expect(isSafe == (castOperator == "as?"))
        #expect(branches.count == 1)
        #expect(elseExpr != nil)
    }
}

@Suite
struct WhenBranchBodyConsumedCountLeanTests {

    @Test
    func assignmentFallbackResumesAtTheNextEntryAndElse() throws {
        let source = """
        fun assign(subject: Int, input: Any, values: IntArray) {
            var result = 0
            when (subject) {
                1 -> result = ((input as Int)) 2 -> result += values[0] else -> result = (30)
            }
            println(result)
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "assign", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = function.body else {
            Issue.record("Expected a function block")
            return
        }
        try #require(statements.count == 3)
        guard case let .whenExpr(_, branches, elseExpr, _) = ast.arena.expr(statements[1]) else {
            Issue.record("Expected a when statement")
            return
        }
        try #require(branches.count == 2)
        let firstCondition = try #require(branches[0].conditions.first)
        let secondCondition = try #require(branches[1].conditions.first)
        let fallback = try #require(elseExpr)
        guard case .intLiteral(1, _) = ast.arena.expr(firstCondition),
              case .localAssign = ast.arena.expr(branches[0].body),
              case .intLiteral(2, _) = ast.arena.expr(secondCondition),
              case .compoundAssign(.plusAssign, _, _, _) = ast.arena.expr(branches[1].body),
              case let .localAssign(_, fallbackValue, _) = ast.arena.expr(fallback),
              case .intLiteral(30, _) = ast.arena.expr(fallbackValue),
              case .call = ast.arena.expr(statements[2])
        else {
            Issue.record("Expected both assignment entries, the else assignment, and the following call")
            return
        }
    }
}

@Suite
struct WhenBranchBodyEndLeanTests {

    @Test(arguments: [
        ("value as Box<Int>", true),
        ("value >", false),
        ("downTo", true),
        ("value downTo", false),
        ("value step downTo", true),
    ])
    func authoritativeScannerPreservesCastAndInfixBoundaries(body: String, stopsAtElse: Bool) throws {
        let lexed = lex(body + "\nelse ->")
        let tokens = lexed.tokens.dropLast()
        let scanner = BuildASTPhase.ExpressionParser(
            tokens: tokens, interner: lexed.interner, astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        let elseIndex = try #require(tokens.firstIndex { $0.kind == .keyword(.else) })
        #expect(scanner.findWhenBranchBodyEnd(startIndex: tokens.startIndex)
                == (stopsAtElse ? elseIndex : tokens.endIndex))
    }

    @Test
    func typedWhenBranchBodyEndRetainsDelimiterAndContinuationOffsets() {
        func word(_ bits: [UInt64]) -> UInt64 {
            bits.reduce(0) { $0 | (UInt64(1) << $1) }
        }
        let identifier = word([29, 35, 44])
        let semicolon = word([8])
        let newlineElse = word([30, 38])
        let arrow = word([9, 28, 43])
        let cases: [([UInt64], UInt64)] = [
            ([], 0),
            ([semicolon, identifier], 0),
            ([word([5]), identifier], 0),
            ([identifier, word([0]), semicolon, word([1]), semicolon], 4),
            ([identifier, newlineElse, word([31, 45]), identifier, arrow], 1),
            ([identifier, newlineElse, arrow], 1),
            ([identifier, word([22, 27, 28, 43]), newlineElse, arrow], 4),
            ([identifier, word([12, 27, 43]), newlineElse, arrow], 4),
            ([identifier, word([34, 43]), identifier, word([11, 27, 28, 43]),
              identifier, word([12, 27, 43]), newlineElse, arrow], 6),
        ]
        for (words, expected) in cases {
            #expect(LeanParser.whenBranchBodyEnd(words: words) == expected)
        }
    }

    @Test
    func nestedWhenBranchesStillParse() throws {
        let source = """
        fun choose(x: Int): Int = when (x) {
            1 -> x as Int
            2 -> x + 1
            else if x > 0 -> x
            else -> 0
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "choose", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .whenExpr(_, branches, elseExpr, _) = ast.arena.expr(body)
        else {
            Issue.record("Expected choose to keep a complete when expression body")
            return
        }
        #expect(branches.count == 3)
        #expect(elseExpr != nil)
    }

    @Test(arguments: [
        ("else -> mapOf<String, Int>()", 0),
        ("0 -> mapOf<String, List<Int>>()\nelse -> null", 1),
        ("0 -> Pair<String, Int>(\"a\", 1)\nelse -> null", 1),
        ("else -> object : Comparable<Map.Entry<String, Int>> {}", 0),
        ("0 -> x as Map<*, *>\nelse -> x as Map<String, () -> Int>", 1),
        ("0 -> x < 1\n1 -> 1 > x\nelse -> x < 1 && 1 > x", 2),
        ("0 -> run<Int, Int> { a, b -> a }\nelse -> null", 1),
        ("0, 1, -> mapOf<String, Int>()\nelse -> null", 1),
        ("is Map<*, *>, is List<*> -> 1\nelse -> mapOf<String, Int>()", 1),
    ])
    func typeArgumentCommasStayInBranchBody(entries: String, branchCount: Int) throws {
        for source in [
            "fun choose(x: Any) = when (x) {\n\(entries)\n}",
            "fun choose(x: Any) = use(when (x) {\n\(entries)\n}, 2)",
        ] {
            let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
            #expect(ctx.diagnostics.diagnostics.isEmpty)
            let whenExpr = try #require(ast.arena.exprs.compactMap { expr -> (Int, Bool)? in
                guard case let .whenExpr(_, branches, elseExpr, _) = expr else { return nil }
                return (branches.count, elseExpr != nil)
            }.first)
            #expect(whenExpr.0 == branchCount)
            #expect(whenExpr.1)
        }
    }

    @Test
    func subjectlessWhenKeepsTypeArgumentCommas() throws {
        let source = "fun choose(n: Int) = when {\nn < 0 -> emptyMap<String, Int>()\nelse -> Pair<Int, Int>(n, n)\n}"
        let (_, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["Box", "`Box`", "pkg.`Box`", "`pkg`.Box"], ["as", "is"])
    func escapedGenericTypeEndsWhenBranch(typeName: String, operation: String) throws {
        let lexed = lex("when (x) { 1 -> value \(operation) \(typeName)<Int>\nelse -> 0 }")
        let tokens = lexed.tokens.dropLast()
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(tokens: tokens, interner: lexed.interner,
                                                     astArena: arena, diagnostics: lexed.diagnostics)
        let firstArrow = try #require(tokens.firstIndex { $0.kind == .symbol(.arrow) })
        let elseIndex = try #require(tokens.firstIndex { $0.kind == .keyword(.else) })
        #expect(parser.findWhenBranchBodyEnd(startIndex: firstArrow + 1) == elseIndex)

        let id = try #require(parser.parse())
        guard case let .whenExpr(_, branches, elseExpr, _) = arena.expr(id) else {
            Issue.record("Expected complete when expression")
            return
        }
        #expect(branches.count == 1)
        #expect(elseExpr != nil)
        let branch = try #require(branches.first)
        switch arena.expr(branch.body) {
        case .asCast: #expect(operation == "as")
        case .isCheck: #expect(operation == "is")
        default: Issue.record("Expected cast or type check branch")
        }
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct WhenInfixExpressionBodyTests {
    @Test
    func day18ShapedExpressionRetainsChainedInfixArgument() throws {
        let source = """
        class Day18 {
            private fun parseRowPart1(input: String): Pair<Point2D, Int> =
                when (input[0]) {
                    'U' -> NORTH
                    'D' -> SOUTH
                    'L' -> WEST
                    'R' -> EAST
                    else -> throw IllegalStateException("Bad direction $input")
                } to input.substringAfter(" ").substringBefore(" ").toInt()
            private fun parseRowPart2(input: String) = input
        }
        """
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let function = try #require(firstFunDecl(named: "parseRowPart1", in: ast, interner: ctx.interner))
        guard case let .expr(pair, _) = function.body,
              case let .memberCall(receiver, callee, _, arguments, _) = ast.arena.expr(pair),
              case let .whenExpr(_, branches, elseExpr, _) = ast.arena.expr(receiver)
        else {
            Issue.record("Expected parseRowPart1 to retain the when receiver and infix call")
            return
        }
        #expect(ctx.interner.resolve(callee) == "to")
        #expect(branches.count == 4)
        #expect(elseExpr != nil)
        #expect(arguments.count == 1)
        guard case let .memberCall(_, argumentCallee, _, _, _) = ast.arena.expr(try #require(arguments.first).expr) else {
            Issue.record("Expected the chained infix argument to remain in parseRowPart1")
            return
        }
        #expect(ctx.interner.resolve(argumentCallee) == "toInt")
        #expect(firstFunDecl(named: "parseRowPart2", in: ast, interner: ctx.interner) != nil)
    }

    @Test(arguments: [false, true], [false, true])
    func whenToPairPreservesFunctionBody(member: Bool, blockBody: Bool) throws {
        let expression = """
        when (flag) {
            true -> 1
            false -> 2
        } to 3
        """
        let body = blockBody ? "{ return \(expression) }" : "= \(expression)"
        let declarations = """
        \(member ? "private " : "")fun choose(flag: Boolean): Pair<Int, Int> \(body)
        fun after() = 4
        class After
        val marker = 5
        """
        let source = (member ? "class Demo {\n\(declarations)\n}" : declarations)
            + "\nfun main() {}"
        let (ast, ctx) = try buildASTModule(from: source, includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let choose = try #require(firstFunDecl(named: "choose", in: ast, interner: ctx.interner))
        let pair: ExprID
        if blockBody {
            guard case let .block(statements, _) = choose.body,
                  statements.count == 1,
                  case let .returnExpr(value, _, _) = ast.arena.expr(statements[0])
            else {
                Issue.record("Expected a block body returning the complete infix expression")
                return
            }
            pair = try #require(value)
        } else {
            guard case let .expr(value, _) = choose.body else {
                Issue.record("Expected the infix expression to remain an expression body")
                return
            }
            pair = value
        }
        guard case let .memberCall(receiver, callee, _, arguments, _) = ast.arena.expr(pair),
              case let .whenExpr(_, branches, _, _) = ast.arena.expr(receiver)
        else {
            Issue.record("Expected an infix call with the when expression as receiver")
            return
        }
        #expect(ctx.interner.resolve(callee) == "to")
        #expect(branches.count == 2)
        #expect(arguments.count == 1)
        guard case let .intLiteral(value, _) = ast.arena.expr(try #require(arguments.first).expr) else {
            Issue.record("Expected the infix argument to be retained")
            return
        }
        #expect(value == 3)
        #expect(firstFunDecl(named: "after", in: ast, interner: ctx.interner) != nil)
        let file = try #require(ast.files.first)
        #expect(file.topLevelDecls.count == (member ? 2 : 5))
        #expect(file.topLevelDecls.filter {
            guard case let .funDecl(function) = ast.arena.decl($0) else { return false }
            return ctx.interner.resolve(function.name) == "main"
        }.count == 1)
        if member {
            guard case let .classDecl(demo) = ast.arena.decl(try #require(file.topLevelDecls.first)) else {
                Issue.record("Expected the member declarations to remain in Demo")
                return
            }
            #expect(demo.memberFunctions.count == 2)
            #expect(demo.nestedClasses.count == 1)
            #expect(demo.memberProperties.count == 1)
        }
    }
}

@Suite
struct WhenSubjectDeclarationParsingTests {
    @Test(arguments: ["Int?", "Long", "List<String?>", "(Int) -> String", "kotlin.Int?"])
    func preservesSubjectAnnotationAndSnapshot(_ annotation: String) throws {
        let lexed = lex("when (val value: \(annotation) = null) { null -> 1; else -> 2 }")
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let id = try #require(parser.parse())
        guard case let .whenExpr(subject, branches, elseExpr, _) = arena.expr(id) else {
            Issue.record("Expected a when expression")
            return
        }
        let subjectID = try #require(subject)
        guard case .nullLiteral = arena.expr(subjectID) else {
            Issue.record("Expected the subject initializer to be preserved")
            return
        }
        #expect(branches.count == 1)
        #expect(elseExpr != nil)
        #expect(arena.whenSubjectVarName(for: id) == lexed.interner.intern("value"))
        let typeRef = try #require(arena.whenSubjectTypeRef(for: id))
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
        let encoded = try JSONEncoder().encode(arena.snapshot())
        let restored = ASTArena(snapshot: try JSONDecoder().decode(ASTArenaSnapshot.self, from: encoded))
        #expect(restored.whenSubjectTypeRef(for: id) == typeRef)
        #expect(restored.typeRef(typeRef) == arena.typeRef(typeRef))

        var legacy = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        legacy.removeValue(forKey: "whenSubjectTypeRefs")
        let legacySnapshot = try JSONDecoder().decode(
            ASTArenaSnapshot.self, from: JSONSerialization.data(withJSONObject: legacy)
        )
        #expect(legacySnapshot.whenSubjectTypeRefs.isEmpty)
    }

    @Test(arguments: [
        "when (val value = 1) { else -> value }",
        "when (val get = 1) { else -> get }",
        "when (1) { else -> 2 }",
    ])
    func unannotatedSubjectsRemainUnannotated(_ source: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(), interner: lexed.interner,
            astArena: arena, diagnostics: lexed.diagnostics
        )
        let id = try #require(parser.parse())
        #expect(arena.whenSubjectTypeRef(for: id) == nil)
        #expect(parser.current() == nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
#endif
