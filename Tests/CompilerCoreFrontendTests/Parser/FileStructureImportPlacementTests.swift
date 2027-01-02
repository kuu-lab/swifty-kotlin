@testable import CompilerCore
import JVMFrontend
@testable import CompilerTestSupport
import Testing

@Suite
struct ParserFileStructureTests {}

extension ParserFileStructureTests {
    @Test(arguments: [
        ("package p", true),
        ("package a.b.c\nfun f() = 0", true),
        ("package suspend", true),
        ("package p.suspend", true),
        ("package where", true),
        ("package `when`.`space name`", true),
        ("package p; import q.Name; fun f() = 0", true),
        ("package p\nimport q.*\nfun f() = 0", true),
        ("package p<T>\nfun f() = 0", false),
        ("package p & Any", false),
        ("package (Int) -> Unit", false),
        ("package (p)", false),
        ("package p.(Int) -> Unit", false),
        ("package p.", false),
        ("package p..q", false),
        ("package p as alias", false),
        ("package", false),
    ])
    func validatesJVMPackageDottedNames(source: String, accepted: Bool) throws {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(ctx)
        try JVMSourceValidationPhase().run(ctx)
        #expect(ctx.diagnostics.hasError == !accepted, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func fileLoopKeepsEnumAndCompanionAsDeclarations() throws {
        let lexed = lex("enum class E { A; companion object {} }")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let (arena, root) = parser.parseFile()
        let declarations = arena.children(of: root).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }
        #expect(arena.node(root).kind == .kotlinFile)
        #expect(declarations.map { arena.node($0).kind } == [.classDecl])
        let declaration = try #require(declarations.first)
        let body = try #require(arena.children(of: declaration).compactMap { child -> NodeID? in
            guard case let .node(id) = child, arena.node(id).kind == .block else { return nil }
            return id
        }.first)
        let members = arena.children(of: body).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }
        #expect(members.map { arena.node($0).kind } == [.enumEntry, .objectDecl])
        let companion = try #require(members.first { arena.node($0).kind == .objectDecl })
        let header = arena.children(of: companion).compactMap { child -> TokenKind? in
            guard case let .token(id) = child else { return nil }
            return arena.token(id)?.kind
        }
        #expect(header.prefix(2).elementsEqual([.keyword(.companion), .keyword(.object)]))
        #expect(parser.stream.index == lexed.tokens.count - 1)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

#if canImport(Testing)
extension ParserFileStructureTests {
    @Test(arguments: [
        ("", [Int]()),
        ("// comment\n", []),
        (" \t\r\n", []),
        ("// 日本語😀\n", []),
        ("import p.A", [1]),
        ("import p.A\nimport p.B", [2]),
        ("import p.A\npackage p", [1]),
        ("import p.A\npackage p\nimport p.B\nimport p.C", [1, 2]),
    ])
    func fileEOFFinalizesImportsWithoutConsumingEOF(source: String, groupSizes: [Int]) {
        let lexed = lex(source)
        for tokens in [lexed.tokens, Array(lexed.tokens.dropLast())] {
            let diagnostics = DiagnosticEngine()
            let parser = KotlinParser(tokens: tokens, interner: lexed.interner, diagnostics: diagnostics)
            let parsed = parser.parseFile()
            let groups = parsed.arena.children(of: parsed.root).compactMap { child -> NodeID? in
                guard case let .node(id) = child, parsed.arena.node(id).kind == .importList else { return nil }
                return id
            }

            #expect(groups.map { parsed.arena.children(of: $0).count } == groupSizes)
            #expect(parser.stream.index == lexed.tokens.count - 1)
            #expect(parser.stream.peek().kind == .eof)
            #expect(!parsed.arena.tokens.contains { $0.kind == .eof })
            if groupSizes.isEmpty {
                #expect(lexed.tokens.count == 1)
                let location = SourceLocation(
                    file: tokens.isEmpty ? .invalid : FileID(rawValue: 0),
                    offset: tokens.isEmpty ? 0 : source.utf8.count
                )
                #expect(parsed.arena.node(parsed.root).range == SourceRange(start: location, end: location))
            }
            #expect(diagnostics.diagnostics.isEmpty)
        }
    }

    @Test
    func fileEOFStopsBeforeLaterTokensAndFinishesPendingImports() throws {
        let lexed = lex("import p.A\nimport p.B\nfun after() {}")
        let stop = try #require(lexed.tokens.firstIndex { $0.kind == .keyword(.fun) })
        var tokens = lexed.tokens
        tokens.insert(try #require(lexed.tokens.last), at: stop)
        let parser = KotlinParser(tokens: tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let parsed = parser.parseFile()
        let groups = parsed.arena.nodes.filter { $0.kind == .importList }

        #expect(parser.stream.index == stop)
        #expect(parser.stream.peek().kind == .eof)
        #expect(groups.map(\.childCount) == [2])
        #expect(!parsed.arena.nodes.contains { $0.kind == .funDecl })
        #expect(!parsed.arena.tokens.contains { $0.kind == .eof })
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
#endif

#if canImport(Testing)
extension ParserFileStructureTests {
    @Test(arguments: [
        ("package p\npackage p\n", false),
        ("val x = 1\npackage p\npackage p\n", true),
        ("package p\nval x = 1\npackage p\n", true),
        ("package p\nimport p.Name\npackage p\n", false),
    ])
    func repeatingPackagePreservesImportPlacement(prefix: String, late: Bool) {
        let source = prefix + "import p.Other\nfun after() {}"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let parsed = parser.parseFile()

        #expect(parser.stream.index == lexed.tokens.count - 1)
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(parsed.arena.nodes.count { $0.kind == .packageHeader } == 2)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
        let diagnostics = lexed.diagnostics.diagnostics
        if late {
            #expect(diagnostics.map(\.code) == ["KSWIFTK-PARSE-0017"])
            #expect(diagnostics.first?.primaryRange?.start.offset == prefix.utf8.count)
        } else {
            #expect(diagnostics.isEmpty)
        }
    }
}
#endif

#if canImport(Testing)
extension ParserFileStructureTests {
    @Test(arguments: [
        ("", false, 0),
        ("import p.A", false, 0),
        ("fun f() {}; val x = 1", false, 0),
        ("println(1)", true, 0),
        ("import p.A\nprintln(1)", true, 0),
        ("package p\nprintln(1)", false, 1),
        ("println(1)\npackage p", false, 1),
        ("private package p\nprintln(1)", true, 1),
        ("@file:Suppress(\"unused\") package p\nprintln(1)", true, 1),
        ("private package p\nprintln(1)\npackage q", false, 2),
    ])
    func fileKindDependsOnStatementAndDirectPackage(source: String, script: Bool, packageHeaders: Int) {
        let parsed = parse(source)
        #expect(parsed.arena.node(parsed.root).kind == (script ? .script : .kotlinFile))
        #expect(parsed.arena.nodes.count { $0.kind == .packageHeader } == packageHeaders)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}
#endif

#if canImport(Testing)
extension ParserFileStructureTests {
    @Test
    func fileLoopCompletesLongImportRun() {
        let count = 20_000
        let lexed = lex(String(repeating: "import p.Name\n", count: count))
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        let parsed = parser.parseFile()

        #expect(parsed.arena.nodes.filter { $0.kind == .importList }.map(\.childCount) == [Int32(count)])
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(parser.stream.index == lexed.tokens.count - 1)
        #expect(parser.stream.peek().kind == .eof)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
#endif

#if canImport(Testing)
extension ParserFileStructureTests {
    @Test(arguments: [
        ("fun f() {};;", false, 2),
        ("class C {};;\nfun f() {}", false, 2),
        ("package p;;;", false, 2),
        ("fun f() {};;\nprintln(1)", true, 2),
        ("import p;;", true, 0),
    ])
    func separatorTokensPreserveFileClassification(source: String, script: Bool, rawSemicolons: Int) {
        let parsed = parse(source)
        let separators = parsed.arena.children(of: parsed.root).count { child in
            guard case let .token(id) = child else { return false }
            return parsed.arena.token(id)?.kind == .symbol(.semicolon)
        }
        #expect(separators == rawSemicolons)
        #expect(parsed.arena.node(parsed.root).kind == (script ? .script : .kotlinFile))
        #expect(!parsed.arena.tokens.contains { $0.kind == .eof })
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}
#endif

#if canImport(Testing)
extension ParserFileStructureTests {
    @Test(arguments: [
        ("", [Int](), [String]()),
        ("package p\nfun f() {}", [], []),
        ("import p.A\nimport p.B", [2], []),
        ("import p.A; import p.B;", [2], []),
        ("import p.A\npackage p\nimport p.B\nimport p.C", [1, 2], []),
        ("import p.A\n@file:Suppress(\"unused\") package p\nimport p.B", [1, 1], []),
        ("import p.A\nval x = 1\nimport p.B\nimport p.C", [1, 2], ["KSWIFTK-PARSE-0017", "KSWIFTK-PARSE-0017"]),
        ("import p.A\nval x = 1", [1], []),
        ("import p.A as ;\nimport p.B\npackage p", [2], ["KSWIFTK-PARSE-0005"]),
    ])
    func groupsConsecutiveImports(source: String, sizes: [Int], diagnosticCodes: [String]) throws {
        let parsed = parse(source)
        let groups = parsed.arena.children(of: parsed.root).compactMap { child -> NodeID? in
            guard case let .node(id) = child, parsed.arena.node(id).kind == .importList else { return nil }
            return id
        }
        #expect(groups.map { parsed.arena.children(of: $0).count } == sizes)
        #expect(parsed.diagnostics.diagnostics.map(\.code) == diagnosticCodes)
        for group in groups {
            let children = parsed.arena.children(of: group)
            let headers = children.compactMap { child -> SyntaxNode? in
                guard case let .node(id) = child else { return nil }
                return parsed.arena.node(id)
            }
            #expect(headers.count == children.count)
            #expect(headers.allSatisfy { $0.kind == .importHeader })
            let first = try #require(headers.first)
            let last = try #require(headers.last)
            #expect(parsed.arena.node(group).range == SourceRange(start: first.range.start, end: last.range.end))
        }
    }
}
#endif

#if canImport(Testing)
extension ParserFileStructureTests {
    @Test(arguments: ["context", "annotation", "modifier"])
    func exhaustedTopLevelLookaheadRecoversThroughParseFile(prefix: String) throws {
        let work = KotlinParser.declarationLookaheadWorkLimit
        let exhausted = switch prefix {
        case "context": "context(" + String(repeating: "x, ", count: work) + "x)"
        case "annotation": "@Tag(" + String(repeating: "1, ", count: work) + "1)"
        default: String(repeating: "private\n", count: work + 1)
        }
        let source = exhausted + "\nfun after() {}"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let parsed = parser.parseFile()
        let root = parsed.arena.node(parsed.root)
        let functions = parsed.arena.children(of: parsed.root).compactMap { child -> NodeID? in
            guard case let .node(id) = child, parsed.arena.node(id).kind == .funDecl else { return nil }
            return id
        }
        #expect(functions.count == 1)
        let function = try #require(functions.first)
        let keywordOffsets = parsed.arena.children(of: function).compactMap { child -> Int? in
            guard case let .token(id) = child,
                  let token = parsed.arena.token(id), token.kind == .keyword(.fun)
            else { return nil }
            return token.range.start.offset
        }

        #expect(root.kind == .script)
        #expect(keywordOffsets == [exhausted.utf8.count + 1])
        #expect(lexed.diagnostics.diagnostics.count { $0.code == "KSWIFTK-PARSE-0007" } == 1)
        #expect(!lexed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0032" })
        #expect(parser.stream.index == lexed.tokens.count - 1)
        #expect(parser.stream.peek().kind == .eof)
    }
}
#endif

#if canImport(Testing)
extension ParserFileStructureTests {

    @Test
    func extraneousTopLevelBraceRecoversBeforeNextDeclaration() throws {
        let source = "}\nfun after() {}"
        let parsed = parse(source)
        let nodes = parsed.arena.children(of: parsed.root).compactMap { child -> SyntaxNode? in
            guard case let .node(id) = child else { return nil }
            return parsed.arena.node(id)
        }
        #expect(nodes.map(\.kind) == [.statement, .funDecl])
        #expect(nodes.first?.range.end.offset == 1)
        #expect(nodes.last?.range.start.offset == 2)
        let diagnostic = try #require(parsed.diagnostics.diagnostics.first)
        #expect(parsed.diagnostics.diagnostics.count == 1)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0006")
        #expect(diagnostic.message == "Skipped 1 unexpected token(s).")
        #expect(diagnostic.primaryRange == parsed.tokens[0].range)
        #expect(!parsed.arena.tokens.contains { $0.kind == .eof })
    }
}
#endif

extension ParserFileStructureTests {
    @Test
    func topLevelSemicolonFilteringPreservesExpressionASTAndDiagnostics() throws {
        let (ast, context) = try buildASTModule(from: "val answer = if (true) { 1; 2 };")
        let arena = ast.arena
        let expression = ExprID(rawValue: Int32(try #require(arena.exprs.firstIndex { expression in
            if case .ifExpr = expression { return true }
            return false
        })))
        guard case let .ifExpr(condition, thenExpr, elseExpr, _) = arena.expr(expression),
              case .boolLiteral(true, _) = arena.expr(condition),
              case let .blockExpr(statements, trailing, _) = arena.expr(thenExpr) else {
            Issue.record("Expected an if expression with a block")
            return
        }
        let children = statements + [trailing].compactMap { $0 }
        let literals = children.compactMap { child -> Int64? in
            guard case let .intLiteral(value, _) = arena.expr(child) else { return nil }
            return value
        }
        #expect(elseExpr == nil)
        #expect(children.count == 2)
        #expect(literals == [1, 2])
        assertExpectedDiagnostics([], in: context.diagnostics.diagnostics)
    }

}

@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportPlacementTests {
    @Test
    func bundledStdlibImportsPrecedeDeclarations() {
        let sources = BundledStdlib.bundledStdlibSources()
        #expect(!sources.isEmpty)
        for source in sources {
            let parsed = parse(String(decoding: source.contents, as: UTF8.self))
            #expect(
                !parsed.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0017" },
                "Import after a declaration in \(source.path)"
            )
        }
    }

    @Test(arguments: [
        "val x = 1",
        "var x = 1",
        "fun before() {}",
        "class Before",
        "interface Before",
        "object Before {}",
        "typealias Before = Int",
        "@Deprecated(\"old\") fun before() {}",
        "context(value: Int) fun before() {}",
        "println(1)",
    ])
    func importAfterFileBodyIsRejected(body: String) throws {
        let source = "\(body)\nimport kotlin.math.PI\nfun after() {}"
        let parsed = parse(source)
        let diagnostic = try #require(parsed.diagnostics.diagnostics.first)

        #expect(parsed.diagnostics.diagnostics.count == 1)
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.code == "KSWIFTK-PARSE-0017")
        #expect(diagnostic.message == "Imports are only allowed in the beginning of file.")
        #expect(diagnostic.primaryRange?.start.offset == body.utf8.count + 1)
        #expect(diagnostic.primaryRange?.end.offset == body.utf8.count + 7)
        #expect(parsed.arena.nodes.contains { $0.kind == .funDecl && $0.range.start.offset > body.utf8.count })
    }

    @Test
    func issueReproductionIsRejected() {
        let parsed = parse("""
        package p
        val x = 1
        import kotlin.math.PI
        fun main() { println(x) }
        """)

        #expect(parsed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0017"])
        #expect(parsed.arena.node(parsed.root).kind == .kotlinFile)
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test(arguments: [
        "val x = 1; import kotlin.math.PI; fun after() {}",
        "import kotlin.math.E\nval x = 1\nimport kotlin.math.PI as circle\nfun after() {}",
        "class Before\nimport kotlin.math.*\nfun after() {}",
        "val x = 1\n@file:Suppress(\"unused\")\nimport kotlin.math.PI\nfun after() {}",
    ])
    func importVariantsAfterDeclarationsAreRejected(source: String) {
        let parsed = parse(source)
        #expect(parsed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0017"])
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test
    func everyLateImportIsDiagnosed() {
        let parsed = parse("""
        val x = 1
        import kotlin.math.PI
        import kotlin.math.E as e
        import kotlin.math.*
        fun after() {}
        """)

        #expect(parsed.diagnostics.diagnostics.map(\.code) == Array(repeating: "KSWIFTK-PARSE-0017", count: 3))
        #expect(parsed.arena.nodes.count { $0.kind == .funDecl } == 1)
    }

    @Test(arguments: [
        "",
        "package p\n",
        "@file:Suppress(\"unused\")\n",
        "@file:Suppress(\"unused\")\npackage p\n",
    ])
    func importsBeforeDeclarationsRemainValid(header: String) {
        let parsed = parse("""
        \(header)import kotlin.math.PI
        import kotlin.math.E as e
        import kotlin.math.*
        val x = 1
        fun main() { println(x) }
        """)

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.nodes.count { $0.kind == .importHeader } == 3)
        #expect(parsed.arena.nodes.count { $0.kind == .importList } == 1)
    }

    @Test
    func scriptImportsBeforeStatementsRemainValid() {
        let parsed = parse("import kotlin.math.PI\nprintln(PI)")
        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(parsed.arena.node(parsed.root).kind == .script)
    }
}
