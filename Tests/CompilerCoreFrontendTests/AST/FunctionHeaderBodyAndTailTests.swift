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
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true) println(1) else println(2)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func tryCatchFinallyParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            try println(1) catch (e: Exception) println(2) finally println(3)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func whenEntryBodiesParseEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else -> println(2)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func multilineIfElseParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true)
                println(1)
            else
                println(2)
        }
        """, includeStdlib: false)
        _ = ast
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
