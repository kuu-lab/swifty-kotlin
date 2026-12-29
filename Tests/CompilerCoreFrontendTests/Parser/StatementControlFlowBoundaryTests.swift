@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ParserControlFlowBoundaryTests {}

extension ParserControlFlowBoundaryTests {

    @Test(arguments: [
        ("try |1 finally {}", false),
        ("try {} catch(e: Exception) |1", false),
        ("try {} finally |1", false),
        ("try {} finally|", false),
        ("try {} finally {}", false),
        ("try {} catch(e: Exception) {} finally {}", false),
        ("try {}", true),
    ])
    func tryClausesRequireBlockBodies(markedSource: String, expectsMissingHandler: Bool) throws {
        let marker = markedSource.firstIndex(of: "|")
        let expectedOffset = marker.map { markedSource[..<$0].utf8.count }
        var source = markedSource
        if let marker { source.remove(at: marker) }
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseTryStatement(inBlock: true)
        #expect(parser.arena.node(node).kind == .tryExpr)
        #expect(parser.stream.peek().kind == .eof)

        let blockDiagnostics = lexed.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0004" &&
                $0.message == "Expected a block body for 'try', 'catch', or 'finally'."
        }
        #expect(blockDiagnostics.count == (expectedOffset == nil ? 0 : 1))
        if let expectedOffset {
            let diagnostic = try #require(blockDiagnostics.first)
            #expect(diagnostic.severity == .error)
            #expect(diagnostic.primaryRange?.start.offset == expectedOffset)
        } else if expectsMissingHandler {
            #expect(lexed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0016" })
        } else {
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test(arguments: [
        ("while (ready())\n    work()\n    after()", true),
        ("do { work() } while (ready())\n    after()", false),
        ("loop@ do { work() } while (ready())\n    after()", false),
    ])
    func controlFlowConditionPreservesFollowingASTStatement(source: String, standalone: Bool) throws {
        let (ast, context) = try buildASTModule(from: "fun test() {\n" + source + "\n}", includeStdlib: false)
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: context.interner))
        guard case let .block(statements, _) = function.body else {
            Issue.record("Expected a block body")
            return
        }
        try #require(statements.count == 2)
        guard case let .call(afterCallee, _, _, _) = ast.arena.expr(statements[1]),
              case let .nameRef(afterName, _) = ast.arena.expr(afterCallee)
        else {
            Issue.record("Expected the call following the loop")
            return
        }
        #expect(context.interner.resolve(afterName) == "after")

        switch ast.arena.expr(statements[0]) {
        case let .whileExpr(_, body, _, _):
            #expect(standalone)
            guard case let .call(workCallee, _, _, _) = ast.arena.expr(body),
                  case let .nameRef(workName, _) = ast.arena.expr(workCallee)
            else {
                Issue.record("Expected the next line to be the loop body")
                return
            }
            #expect(context.interner.resolve(workName) == "work")
        case .doWhileExpr:
            #expect(!standalone)
        default:
            Issue.record("Expected the first statement to be a loop")
        }
    }

}

#if canImport(Testing)
extension ParserControlFlowBoundaryTests {
    @Test(arguments: [
        ("run {}", ""),
        ("run { work() }", ""),
        ("init {}", ""),
        ("run {};", ""),
        ("run {}", " }"),
    ])
    func nestedBlockExtendsStatementRange(source: String, trailing: String) throws {
        let lexed = lex(source + trailing)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseStatement(inBlock: true)
        let block = try #require(parser.arena.children(of: node).compactMap { child -> NodeID? in
            guard case let .node(id) = child, parser.arena.node(id).kind == .block else { return nil }
            return id
        }.first)
        let statementRange = parser.arena.node(node).range
        let blockRange = parser.arena.node(block).range
        #expect(statementRange.start.offset == 0)
        #expect(statementRange.end.offset == source.utf8.count)
        #expect(statementRange.end.offset >= blockRange.end.offset)
        #expect(parser.stream.peek().kind == (trailing.isEmpty ? .eof : .symbol(.rBrace)))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["for (i in xs) use(i)", "while (ready) work()", "do work() while (ready)"])
    func loopKeywordsStillDispatchToLoopStatements(source: String) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseStatement(inBlock: false)

        #expect(parser.arena.node(node).kind == .loopStmt)
        #expect(parser.stream.peek().kind == .eof)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
#endif

#if canImport(Testing)
extension ParserControlFlowBoundaryTests {
    @Test(arguments: [
        ("when {", "", false),
        ("when { else -> 1", "", false),
        ("when (x) { 1 -> 2   ", "", false),
        ("when {}", "", true),
        ("when { else -> 1 }", "", true),
        ("when (x) { 1 -> 2 }", " }", true),
    ])
    func unclosedWhenBodyReportsMissingBraceAtLastToken(
        source: String, trailing: String, closed: Bool
    ) throws {
        let lexed = lex(source + trailing)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseWhenStatement(inBlock: true)
        #expect(parser.arena.node(node).kind == .whenExpr)
        #expect(parser.stream.peek().kind == (trailing.isEmpty ? .eof : .symbol(.rBrace)))

        let unclosed = lexed.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0026" }
        #expect(unclosed.count == (closed ? 0 : 1))
        if !closed {
            let end = try #require(lexed.tokens.dropLast().last).range.end
            let diagnostic = try #require(unclosed.first)
            #expect(diagnostic.severity == .error)
            #expect(diagnostic.primaryRange == SourceRange(start: end, end: end))
        }
        #expect(lexed.diagnostics.diagnostics.count == unclosed.count)
    }

    @Test(arguments: ["", "suspend ", "List<Int>.", "String?.", "(List<Int>?)."])
    func whenSubjectKeepsMultilineContextFunctionType(prefix: String) {
        let lexed = lex("(val item:\ncontext(String) \(prefix)() -> String = value)\nfun after() {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let group = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
        let tokens = parser.arena.children(of: group).compactMap { child -> TokenKind? in
            guard case let .token(id) = child else { return nil }
            return parser.arena.token(id)?.kind
        }
        #expect(tokens.contains(.symbol(.assign)))
        #expect(tokens.last == .symbol(.rParen))
        #expect(parser.stream.peek().kind == .keyword(.fun))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
#endif

#if canImport(Testing)
extension ParserControlFlowBoundaryTests {
    @Test(arguments: [
        ("when { else -> }", true, false),
        ("when (x) { 1 -> }", true, false),
        ("when { else ->", true, false),
        ("when { else }", false, true),
        ("when { else -> {} }", false, false),
        ("when (x) { 1 -> 2; else -> 3 }", false, false),
    ])
    func missingWhenBranchBodyAfterExplicitArrow(source: String, expected: Bool, expectsMissingArrow: Bool) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseWhenStatement(inBlock: true)
        #expect(parser.arena.node(node).kind == .whenExpr)
        #expect(parser.stream.peek().kind == .eof)

        let bodyDiagnostics = lexed.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0004" && $0.message == "Expected branch body after '->'."
        }
        #expect(bodyDiagnostics.count == (expected ? 1 : 0))
        if expected {
            let arrow = try #require(lexed.tokens.firstIndex(where: { $0.kind == .symbol(.arrow) }))
            let diagnostic = try #require(bodyDiagnostics.first)
            #expect(diagnostic.severity == .error)
            #expect(diagnostic.primaryRange == lexed.tokens[arrow + 1].range)
        }
        if expectsMissingArrow {
            #expect(lexed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0010" })
        } else if !expected {
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test
    func whenSubjectPrefixContracts() {
        let cases: [(subject: String, end: TokenKind)] = [
            ("val get = value )", .eof),
            ("val `when`: Array<(T = U)\nfun T> = value )", .eof),
            ("val item: List<(T = U)> =\nfun after() {}", .keyword(.fun)),
            ("val item:\nfun next() = value )", .keyword(.val)),
            ("val item:\n@A Int = value )", .keyword(.val)),
            ("val item:\nopen = value )", .eof),
            ("val item:\nprivate fun next() = value )", .keyword(.val)),
            ("val item: T, U = value )", .keyword(.val)),
            ("var item: T = value )", .keyword(.var)),
        ]
        for fixture in cases {
            let lexed = lex("(\n" + fixture.subject)
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen,
                                          allowsWhenSubjectVariable: true)
            #expect(parser.stream.peek().kind == fixture.end, "\(fixture.subject)")
            if fixture.end == .eof {
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == parser.stream.peek().range)
            }
        }
    }

    @Test(arguments: [
        ("val item:\ncontext = value )", false),
        ("val item:\ncontext? = value )", false),
        ("val item: List<\ncontext(T)> = value )", false),
        ("val item: T\ncontext(receiver: R) fun next() = value )", true),
    ])
    func whenSubjectContextBoundaryUsesTheTypeCursor(subject: String, rejects: Bool) {
        let lexed = lex("(\n" + subject)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
        if rejects {
            #expect(parser.stream.index == 1)
            #expect(parser.stream.peek().kind == .keyword(.val))
            #expect(parser.arena.tokens == [lexed.tokens[0]])
            #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
            #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[1].range)
        } else {
            #expect(parser.stream.atEOF())
            #expect(parser.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test(arguments: [
        ("context = value )", false),
        ("context? = value )", false),
        ("context(receiver: R) fun next() = value )", true),
    ])
    func whenSubjectContextAfterModifiers(subject: String, rejects: Bool) {
        let lexed = lex("(\nval item: T\nprivate inline " + subject)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)

        #expect(parser.modifierDeclarationLookahead == [5: rejects, 6: rejects, 7: rejects])
        if rejects {
            #expect(parser.stream.index == 1)
            #expect(parser.arena.tokens == [lexed.tokens[0]])
            #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
            #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[1].range)
        } else {
            #expect(parser.stream.atEOF())
            #expect(parser.diagnostics.diagnostics.isEmpty)
        }
    }

    @Test
    func whenSubjectPrefixBudgetContracts() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        for typeLength in [limit - 1, limit] {
            let lexed = lex("(\nval subject: " + String(repeating: "T ", count: typeLength) + "= value )")
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen,
                                          allowsWhenSubjectVariable: true)
            if typeLength < limit {
                #expect(parser.stream.atEOF())
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                let assignIndex = 4 + typeLength
                #expect(parser.stream.index == 1)
                #expect(lexed.tokens[assignIndex].kind == .symbol(.assign))
                #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0004"])
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[assignIndex].range)
            }
        }

        let modifiers = String(repeating: "private ", count: limit)
        let lexed = lex("(\nval subject:\n" + modifiers + "fun next() = value )")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
        let firstModifier = 4
        let exhaustedAt = firstModifier + limit
        #expect(parser.stream.index == 1)
        #expect(lexed.tokens[exhaustedAt].kind == .keyword(.fun))
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0004"])
        #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[exhaustedAt].range)
        #expect(parser.modifierDeclarationLookahead[firstModifier] == true)
        #expect(parser.modifierDeclarationLookahead[exhaustedAt] == nil)
        #expect(parser.modifierDeclarationLookahead[1] == nil)
    }

    @Test(arguments: [("when", false, true), ("when }", true, true), ("when {}", false, false), ("when (x) {}", false, false)])
    func subjectlessWhenRequiresBodyAtBoundary(source: String, inBlock: Bool, missing: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let node = parser.parseStatement(inBlock: inBlock)
        #expect(parser.arena.node(node).kind == .whenExpr)
        #expect(parser.stream.peek().kind == (inBlock ? .symbol(.rBrace) : .eof))
        #expect(parser.diagnostics.diagnostics.map(\.code) == (missing ? ["KSWIFTK-PARSE-0004"] : []))
        #expect(parser.diagnostics.diagnostics.first?.primaryRange == (missing ? parser.stream.peek().range : nil))
        if missing { #expect(parser.arena.node(node).range == lexed.tokens[0].range) }
    }
    @Test func subjectlessWhenInsideFunctionLeavesOwnerBrace() {
        let lexed = lex("fun demo() { when }")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseFile()
        #expect(parser.stream.atEOF())
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0004"])
        #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens.dropLast().last?.range)
    }

    @Test
    func whenSubjectModifierProbeUsesTheTypeCursor() {
        let subjectStart = 1
        let firstModifier = 4
        let lastModifier = 5
        let terminal = 6
        for (type, declares) in [("private\ninline T", false), ("private\ninline fun next()", true)] {
            let lexed = lex("(\nval subject:\n" + type + " = value )")
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
            parser.modifierDeclarationLookahead[subjectStart] = !declares
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
            #expect(parser.modifierDeclarationLookahead == [
                subjectStart: !declares, firstModifier: declares, lastModifier: declares, terminal: declares,
            ])
            #expect(parser.stream.atEOF() == !declares)
            #expect(parser.diagnostics.diagnostics.map(\.code) == (declares ? ["KSWIFTK-PARSE-0004"] : []))
            if declares {
                #expect(parser.stream.index == subjectStart)
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[subjectStart].range)
            }
        }

        let lexed = lex("(\nval subject:\nopen = value )")
        for cached in [false, true] {
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
            parser.modifierDeclarationLookahead[firstModifier] = cached
            _ = parser.parseBalancedGroup(opening: .lParen, closing: .rParen, allowsWhenSubjectVariable: true)
            #expect(parser.modifierDeclarationLookahead == [firstModifier: cached])
            #expect(parser.stream.atEOF() == !cached)
            #expect(parser.diagnostics.diagnostics.map(\.code) == (cached ? ["KSWIFTK-PARSE-0004"] : []))
        }
    }
}
#endif

import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct StatementKindLeanTests {

    @Test
    func typedStatementKindRetainsLeadingKindAndChildBits() {
        let cases: [(UInt64, [UInt64], UInt64)] = [
            (1, [], 1), (2, [1, 2], 2), (3, [0], 3),
            (4, [0, 2], 4), (4, [1], 4), (4, [0, 0], 0),
            (4, [], 0), (0, [1, 2], 0), (5, [1], 0), (4, [3], 4),
        ]
        for (leadClass, children, expected) in cases {
            #expect(LeanParser.statementKind(leadClass: leadClass, children: children) == expected)
        }
    }

    @Test
    func functionCallParsesAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            println(1)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func trailingLambdaCallParsesAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            run {
                println(1)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func bareIdentifierStatementParsesAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            val x = 1
            x
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func emptyWhenConditionListKeepsActualArrowLocation() throws {
        let source = "when { -> {}; true, -> {}; else -> {} }"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let root = parser.parseWhenStatement(inBlock: false)
        let arrow = try #require(lexed.tokens.first { $0.kind == .symbol(.arrow) })
        let firstClose = try #require(lexed.tokens.first { $0.kind == .symbol(.rBrace) })
        let comma = try #require(lexed.tokens.first { $0.kind == .symbol(.comma) })
        let lists = parser.arena.nodes.filter { $0.kind == .whenConditionList }
        let entries = parser.arena.nodes.filter { $0.kind == .whenEntry }
        try #require(lists.count == 2)
        try #require(entries.count == 3)
        #expect(arrow.range.start.offset > 0)
        #expect(lists[0].childCount == 0)
        #expect(lists[0].range == SourceRange(start: arrow.range.start, end: arrow.range.start))
        #expect(entries[0].range == SourceRange(start: arrow.range.start, end: firstClose.range.end))
        // The ordinary condition list keeps the trailing comma and else creates no list.
        #expect(lists[1].childCount == 2)
        #expect(lists[1].range.start.offset == "when { -> {}; ".utf8.count)
        #expect(lists[1].range.end == comma.range.end)
        #expect(parser.arena.node(root).kind == .whenExpr)
        #expect(parser.stream.atEOF())
        #expect(lexed.diagnostics.diagnostics.isEmpty) // AST layer owns missing-condition diagnostic.
    }

    @Test
    func ifWhenTryStatementsParseAsBefore() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true) println(1)
            when (1) {
                1 -> println(1)
                else -> println(2)
            }
            try {
                println(1)
            } catch (e: Exception) {
                println(2)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test(arguments: ["while (true)", "for (i in xs)", "do"])
    func missingLoopBodyPreservesEnclosingBraceAndHeaderRange(header: String) throws {
        let lexed = lex("{ \(header) }")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let block = parser.parseBlock()
        let loopIndex = try #require(parser.arena.nodes.firstIndex { $0.kind == .loopStmt })
        let loop = parser.arena.node(NodeID(rawValue: Int32(loopIndex)))
        let closing = try #require(lexed.tokens.first { $0.kind == .symbol(.rBrace) })
        #expect(loop.range.end.offset == "{ \(header)".utf8.count)
        #expect(loop.range.end.file == closing.range.start.file)
        #expect(parser.arena.node(block).range.end == closing.range.end)
        #expect(parser.stream.atEOF())
        #expect(!lexed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0026" })
        let last = try #require(parser.arena.children(of: NodeID(rawValue: Int32(loopIndex))).last)
        guard case .node(let emptyBody) = last else { Issue.record("Expected retained empty loop body"); return }
        #expect(parser.arena.node(emptyBody).childCount == 0)

        let endLexed = lex(header + "  ")
        let endParser = KotlinParser(tokens: endLexed.tokens, interner: endLexed.interner, diagnostics: endLexed.diagnostics)
        let endLoop = endParser.parseLoopStatement(inBlock: true)
        #expect(endParser.arena.node(endLoop).range.end.offset == header.utf8.count)
        #expect(endParser.stream.atEOF())
    }

    @Test(arguments: ["while (true) {}", "for (i in xs) {}", "do {} while (true)", "while (true);", "for (i in xs);"])
    func completeLoopBodiesKeepTheirWholeRange(source: String) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let loop = parser.parseLoopStatement(inBlock: true)
        #expect(parser.arena.node(loop).range.end.offset == source.utf8.count)
        #expect(parser.stream.atEOF())
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
