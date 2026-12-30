@testable import CompilerCore
@testable import CompilerTestSupport
import Testing
import Foundation

@Suite struct JVMInlineBodyDeferralTests {
    @Test(arguments: [
        ("inline fun candidate(x: Int) { val n = x; use(n) }", true),
        ("inline fun candidate() { use(\"contract class\"); use(`class`); use(Contract) }", true),
        ("fun candidate() { use(1); use(2) }", false),
        ("@Marker inline fun candidate() { use(1); use(2) }", false),
        ("context(c: String) inline fun candidate() { use(1); use(2) }", false),
        ("inline fun candidate(x: Int = 1) { use(x); use(2) }", false),
        ("external inline fun candidate(): Int", false),
        ("inline fun candidate() = run { use(1); use(2) }", false),
        ("inline fun candidate() {}", false),
        ("inline fun candidate() { use(1) }", false),
        ("inline fun candidate() { use(1)\n  ?.also { use(2) } }", false),
        ("inline fun candidate() { use(1); class Local {} }", false),
        ("inline fun candidate() { use(1); val local = object {} }", false),
        ("inline fun candidate() { use(1); typealias Local = Int }", false),
        ("inline fun candidate() { use(1); if (true) { use(super.value) } }", false),
        ("inline fun candidate() { use(1); contract {} }", false),
        ("inline fun candidate() { use(1); use(`contract`) }", false),
    ])
    func stdlibFunctionDeferral(_ source: String, _ shouldDefer: Bool) throws {
        let (context, syntax) = try buildStdlibAST(source)
        let ast = try #require(context.ast)
        let declID = try #require(ast.sortedFiles.first?.topLevelDecls.first)
        guard case let .funDecl(function)? = ast.arena.decl(declID) else {
            Issue.record("Expected candidate function")
            return
        }
        #expect(context.interner.resolve(function.name) == "candidate")
        #expect(context.diagnostics.diagnostics.isEmpty)
        let deferred = context.deferredJVMInlineBodies[declID]
        #expect((deferred != nil) == shouldDefer)
        if let deferred {
            #expect(deferred.arena === syntax)
            #expect(function.body == .block([], deferred.arena.node(deferred.block).range))
        }
    }

    @Test func diagnosesLocalInterfaceEagerly() throws {
        let (context, _) = try buildStdlibAST("inline fun candidate() { use(1); interface Local {} }")
        #expect(context.deferredJVMInlineBodies.isEmpty)
        #expect(context.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0429"])
    }

    private func buildStdlibAST(_ source: String) throws -> (CompilationContext, SyntaxArena) {
        let context = makeCompilationContext(inputs: [], includeStdlib: false)
        let parsed = parse(source, interner: context.interner, diagnostics: context.diagnostics)
        let fileID = FileID(rawValue: 0)
        context.storeFallbackSyntaxTree(fileID: fileID, arena: parsed.arena, root: parsed.root)
        context.jvmStdlibDeclarationFiles.insert(fileID)
        try BuildASTPhase(diagnostics: context.diagnostics).run(context)
        return (context, parsed.arena)
    }
}

@Suite
struct LocalFunctionHeaderTailLeanTests {
    @Test(arguments: [
        ("fun local(x: where): where = x", 0),
        ("fun <T> local(x: where): where = x", 0),
        ("fun <T> local(x: where): where where T : Any = x", 1),
        ("fun <T> local(x: where): where where T : Any { return x }", 1),
        ("fun <`where`> local(x: where): where where `where` : Any = x", 1),
    ])
    func preservesWhereAsReturnTypeAndConstraintName(declaration: String, constraintCount: Int) throws {
        let (ast, context) = try buildASTModule(from: "fun host() { \(declaration) }", includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let hostID = try #require(ast.files.first?.topLevelDecls.first)
        guard case let .funDecl(host) = ast.arena.decl(hostID),
              case let .block(statements, _) = host.body,
              let localID = statements.first,
              case let .localFunDecl(_, _, _, returnType, body, _, _, typeParams, _) = ast.arena.expr(localID),
              let returnType,
              case let .named(path, arguments, nullable) = ast.arena.typeRef(returnType)
        else {
            Issue.record("Expected a local function with a named return type")
            return
        }

        #expect(path.map(context.interner.resolve) == ["where"])
        #expect(arguments.isEmpty && !nullable)
        #expect(body != .unit)
        #expect((typeParams.first?.upperBounds.count ?? 0) == constraintCount)
    }

    @Test(arguments: [
        ("fun local(): = 1", "="),
        ("fun local(): { }", "{"),
        ("fun <T> local(x: T): where T : Any = x", "where"),
        ("fun local():", ":"),
    ])
    func missingReturnTypeUsesBoundaryOrColon(declaration: String, marker: String) throws {
        let prefix = "fun host() { "
        let (_, context) = try buildASTModule(from: prefix + declaration + " }", includeStdlib: false)
        let diagnostics = context.diagnosticsWithCode("KSWIFTK-PARSE-0020", severity: .error)
        let diagnostic = try #require(diagnostics.first)
        let markerStart = try #require(declaration.range(of: marker)?.lowerBound)
        let start = prefix.utf8.count + declaration[..<markerStart].utf8.count

        #expect(diagnostics.count == 1)
        #expect(diagnostic.primaryRange?.start.offset == start)
        #expect(diagnostic.primaryRange?.end.offset == start + marker.utf8.count)
    }
}

@Suite
struct InlineBodyScanLeanTests {

    @Test
    func typedInlineBodyScanRetainsFlagsAndBoundaryWords() {
        let cases: [([UInt64], UInt64, UInt64)] = [
            ([], 0, 0), ([0, 0], 0, 2), ([0, 256], 1, 1),
            ([0, 16], 2, 1), ([0, 16], 0, 2),
            ([0, 32], 15, 1), ([0, 32], 1, 2), ([0, 64], 15, 1),
            ([1, 16, 2, 16], 2, 3), ([0, 7, 16, 8, 16], 2, 4),
            ([0, 128, 0], 0, 2), ([1, 128, 2, 0], 0, 4),
            ([0, 1536], 1, 1), ([0, 2560], 0, 2),
            ([0, 16896], 0, 2), ([0, 13824], 1, 2),
        ]
        for (words, flags, expected) in cases {
            #expect(LeanParser.inlineBodyScan(words: words, flags: flags) == expected)
        }
    }

    @Test
    func ifElseParsesEndToEnd() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun demo() {
            if (true) println(1) else println(2)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ast.arena.exprs.contains {
            if case let .ifExpr(_, _, elseExpr, _) = $0 { return elseExpr != nil }
            return false
        })
    }

    @Test
    func unbracedTryCatchFinallyReportsMissingBlocksAndRecovers() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun demo() {
            try println(1) catch (e: Exception) println(2) finally println(3)
        }
        """, includeStdlib: false)
        let missingBlocks = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0004" &&
                $0.message == "Expected a block body for 'try', 'catch', or 'finally'."
        }
        #expect(missingBlocks.count == 3)
        #expect(missingBlocks.allSatisfy { $0.severity == .error })
        #expect(missingBlocks.compactMap { $0.primaryRange?.start.offset }.sorted() == [21, 53, 72])
        #expect(ast.arena.exprs.contains {
            if case let .tryExpr(_, clauses, finallyExpr, _) = $0 {
                return clauses.count == 1 && finallyExpr != nil
            }
            return false
        })
    }

    @Test(arguments: [
        ("try println(1) catch (e: Exception) println(2) finally println(3)", 1, true, 3, []),
        ("try println(1) catch (e: Exception) println(2)", 1, false, 2, []),
        ("try println(1) finally println(3)", 0, true, 2, []),
        ("try { println(1) } catch (e: Exception) println(2) finally { println(3) }", 1, true, 1, []),
        ("try println(a catch b) finally println(3)", 0, true, 2, ["catch"]),
        ("try println(\"${a catch b}\") finally println(3)", 0, true, 2, ["catch"]),
        ("try a `catch` b finally println(3)", 0, true, 2, ["catch"]),
        ("try { println(1) } catch (e: Exception) { println(2) } finally { println(3) }", 1, true, 0, []),
        ("try println(1)\ncatch (e: Exception) println(2)\nfinally println(3)", 1, true, 3, []),
    ])
    func inlineTryRecoveryRetainsHandlersAndOrdinaryInfixCalls(
        source: String, catches: Int, hasFinally: Bool, missingBlocks: Int, infixNames: [String]
    ) throws {
        let (ast, ctx) = try buildASTModule(from: "fun demo() { \(source) }", includeStdlib: false)
        let missing = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-PARSE-0004" &&
                $0.message == "Expected a block body for 'try', 'catch', or 'finally'."
        }
        #expect(missing.count == missingBlocks)
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0016" })
        #expect(ast.arena.exprs.contains {
            if case let .tryExpr(_, clauses, finallyExpr, _) = $0 {
                return clauses.count == catches && (finallyExpr != nil) == hasFinally
            }
            return false
        })
        let actualInfixNames = ast.arena.exprs.enumerated().compactMap { index, expr -> String? in
            guard ast.arena.isInfixCall(ExprID(rawValue: Int32(index))),
                  case let .memberCall(_, name, _, _, _) = expr
            else { return nil }
            return ctx.interner.resolve(name)
        }
        #expect(actualInfixNames == infixNames)
    }

    @Test(arguments: [
        ("a catch b", "catch"), ("a finally b", "finally"),
        ("a `catch` b", "catch"), ("a `finally` b", "finally"),
    ])
    func ordinarySoftHandlerNamesRemainInfixOutsideTry(source: String, name: String) throws {
        let lexed = lex(source)
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let result = try #require(parser.parse())
        guard case let .memberCall(_, callee, _, arguments, _) = arena.expr(result) else {
            Issue.record("Expected ordinary infix call")
            return
        }
        #expect(arena.isInfixCall(result))
        #expect(lexed.interner.resolve(callee) == name)
        #expect(arguments.count == 1)
        #expect(!lexed.diagnostics.hasError)
    }

    @Test(arguments: ["catch", "finally"])
    func labeledSoftHandlerNameDoesNotBecomeHandler(_ label: String) throws {
        let lexed = lex("try { 1 } \(label)@ println(2)")
        let arena = ASTArena()
        let parser = makeLexedExpressionParser(lexed, arena: arena)
        let result = try #require(parser.parse())
        guard case let .tryExpr(_, clauses, finallyExpr, _) = arena.expr(result) else {
            Issue.record("Expected recovered try expression")
            return
        }
        #expect(clauses.isEmpty)
        #expect(finallyExpr == nil)
        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0016"])
        #expect(parser.current()?.range.start.offset == "try { 1 } ".utf8.count)
    }

    @Test
    func whenEntryBodiesParseEndToEnd() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else -> println(2)
            }
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ast.arena.exprs.contains {
            if case let .whenExpr(subject, branches, elseExpr, _) = $0 {
                return subject != nil && branches.count == 1 && elseExpr != nil
            }
            return false
        })
    }

    @Test
    func multilineIfElseParsesEndToEnd() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun demo() {
            if (true)
                println(1)
            else
                println(2)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ast.arena.exprs.contains {
            if case let .ifExpr(_, _, elseExpr, _) = $0 { return elseExpr != nil }
            return false
        })
    }
}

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
        let (ast, ctx) = try buildASTModule(from: """
        fun demo() {
            println(1)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ast.arena.exprs.contains {
            if case let .call(callee, _, args, _) = $0,
               case let .nameRef(name, _) = ast.arena.expr(callee) {
                return ctx.interner.resolve(name) == "println" && args.count == 1
            }
            return false
        })
    }

    @Test
    func trailingLambdaCallParsesAsBefore() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun demo() {
            run {
                println(1)
            }
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ast.arena.exprs.contains {
            if case let .call(callee, _, args, _) = $0,
               case let .nameRef(name, _) = ast.arena.expr(callee) {
                return ctx.interner.resolve(name) == "run" && args.count == 1 && args.first?.isTrailingLambda == true
            }
            return false
        })
    }

    @Test
    func bareIdentifierStatementParsesAsBefore() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun demo() {
            val x = 1
            x
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ast.arena.exprs.contains {
            if case let .nameRef(name, _) = $0 { return ctx.interner.resolve(name) == "x" }
            return false
        })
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
        let (ast, ctx) = try buildASTModule(from: """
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
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(ast.arena.exprs.contains { if case .ifExpr = $0 { return true }; return false })
        #expect(ast.arena.exprs.contains { if case .whenExpr = $0 { return true }; return false })
        #expect(ast.arena.exprs.contains {
            if case let .tryExpr(_, clauses, _, _) = $0 { return clauses.count == 1 }
            return false
        })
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

@Suite
struct TailScanLeanTests {

    @Test
    func testDeclaredTypeMayContinueOnNextLine() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun value()
            : Int = 1
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }

    @Test
    func testDelegateObjectBraceRemainsInPropertyInitializer() throws {
        let (_, ctx) = try buildASTModule(from: """
        interface I
        class Impl : I
        val value: I by object : I {
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }

    @Test
    func testBodylessFunctionStopsBeforeCompanionObject() throws {
        let (ast, ctx) = try buildASTModule(from: """
        abstract class Host {
            abstract fun dropAll()
            companion object {
                fun reset() = 1
            }
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
        let hasCompanion = ast.arena.decls.contains {
            guard case let .objectDecl(decl) = $0 else { return false }
            return decl.modifiers.contains(.companion)
        }
        #expect(hasCompanion)
    }
}

// The previous Swift tail loop is the parity reference. It shares the
// subparsers so the comparison isolates branch, stop, newline, and progress decisions.
// The focused corpus does not end with a when subject, so block parsing is shared directly.
