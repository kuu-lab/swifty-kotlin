@testable import CompilerCore
import Testing
#if canImport(Testing)
import Foundation
@testable import CompilerTestSupport
#endif

@Suite
struct ParserTailLocalScanTests {
    @Test func onlyPurelyLocalPreAndPostActionsAreCommitted() throws {
        let binding = try #require(TailLocalScanScalar(resolve: LeanParser.resolveFeatureSymbol))
        let top: UInt64 = 1 << 16
        let newline: UInt64 = 1 << 10

        func scan(token: UInt64 = 0, next: UInt64 = 0, state: UInt64 = 1 << 16,
                  boundary: LeanParser.TokenCode = .other, previous: LeanParser.TokenCode = .other,
                  label: Bool = false, nextAt: Bool = false, field: Bool = false) throws -> TailLocalScanResult
        {
            try #require(binding.call(.init(
                tokenBits: token, nextTokenBits: next, stateBits: state,
                boundaryKind: UInt8(boundary.rawValue), previousKind: UInt8(previous.rawValue),
                identifierLike: label, nextAt: nextAt, fieldKeyword: field
            )))
        }

        let ordinary = try scan(state: top | 1)
        #expect(ordinary.action == .consumeToken)
        #expect(ordinary.postAction == .continue)
        let semicolon = try scan(token: 1 << 8, next: newline)
        #expect(semicolon.postAction == .break)
        #expect(try scan(next: newline).postAction == nil)
        #expect(try scan(token: 1).action == nil) // Annotation needs genuine-declaration lookahead.
        #expect(try scan(token: 1 << 7, state: top | (1 << 3) | (1 << 10)).action == nil) // Delegate tracker.

        let boundary = try scan(token: newline, boundary: .funKeyword)
        #expect(boundary.stops)
        #expect(boundary.action == nil)
        let label = try scan(token: newline, boundary: .modifier, label: true, nextAt: true)
        #expect(!label.stops)
        #expect(label.action == .consumeToken)

        let backing = try scan(next: 1 << 1, state: top | (1 << 6) | (1 << 17), field: true)
        #expect(backing.backingField)
        #expect(backing.action == .break)
        let type = try scan(token: 1 << 3, state: top | (1 << 8), previous: .colon)
        #expect(type.canStartTypeName)
        #expect(type.action == .consumeToken)
    }
}

@Suite
struct ParserTailScanABITests {
    @Test func everyActionKeepsItsOriginalWireCode() {
        let top: UInt64 = 1 << 16
        let stopsAtFunctionDelegation: UInt64 = 1 << 8
        let annotationComplete: UInt64 = 1 << 23
        let vectors: [(TailScanInput, UInt8)] = [
            (.init(mode: 2, tokenBits: 0, nextTokenBits: 0, stateBits: 1 << 15, oracleBits: 0), 0), // Progress
            (.init(mode: 1, tokenBits: 1 << 8, nextTokenBits: 0, stateBits: top, oracleBits: 0), 1), // Semicolon
            (.init(mode: 0, tokenBits: 1 << 3, nextTokenBits: 0,
                   stateBits: top | stopsAtFunctionDelegation, oracleBits: 0), 2), // Unexpected by
            (.init(mode: 0, tokenBits: 1, nextTokenBits: 0,
                   stateBits: top | stopsAtFunctionDelegation | annotationComplete | (1 << 21), oracleBits: 0), 3),
            (.init(mode: 0, tokenBits: 1, nextTokenBits: 0, stateBits: top | annotationComplete, oracleBits: 0), 4),
            (.init(mode: 0, tokenBits: 1 << 7, nextTokenBits: 0,
                   stateBits: top | (1 << 3) | (1 << 10), oracleBits: 1 << 8), 5), // Delegate brace
            (.init(mode: 0, tokenBits: 1 << 7, nextTokenBits: 0, stateBits: top | 1, oracleBits: 0), 6),
            (.init(mode: 0, tokenBits: 1 << 7, nextTokenBits: 0, stateBits: top, oracleBits: 0), 7),
            (.init(mode: 0, tokenBits: 0, nextTokenBits: 0, stateBits: top, oracleBits: 0), 8),
            (.init(mode: 1, tokenBits: 0, nextTokenBits: 0, stateBits: top, oracleBits: 0), 9),
            (.init(mode: 0, tokenBits: 1 << 5, nextTokenBits: 1 << 6,
                   stateBits: top | stopsAtFunctionDelegation, oracleBits: 0), 10), // Companion object
            (.init(mode: 2, tokenBits: 0, nextTokenBits: 0, stateBits: 0, oracleBits: 0), 11), // Recovery
        ]
        for (input, expected) in vectors {
            #expect(LeanParser.tailScanDecision(input)?.rawValue == expected)
        }
    }
}

extension ParserTailScanABITests {
    private func word(_ bits: [Int]) -> UInt64 {
        bits.reduce(UInt64(0)) { $0 | (UInt64(1) << UInt64($1)) }
    }

    private func decision(
        mode: UInt64,
        token: [Int] = [],
        next: [Int] = [],
        state: [Int] = [],
        oracle: [Int] = []
    ) -> UInt8? {
        LeanParser.tailScanDecision(TailScanInput(
            mode: mode,
            tokenBits: word(token),
            nextTokenBits: word(next),
            stateBits: word(state),
            oracleBits: word(oracle)
        ))?.rawValue
    }

    @Test
    func bridgePreConsumptionActions() throws {
        #expect(try #require(decision(mode: 0, state: [6, 16, 17], oracle: [0])) == 1)
        #expect(try #require(decision(mode: 0, token: [0], state: [8, 16, 21, 23])) == 3)
        #expect(try #require(decision(mode: 0, token: [5], next: [6], state: [8, 16])) == 10)
        #expect(try #require(decision(mode: 0, token: [3], state: [8, 16])) == 2)
        #expect(try #require(decision(mode: 0, state: [16], oracle: [4, 6])) == 1)
        #expect(try #require(decision(mode: 0, token: [0], state: [16, 23])) == 4)
        #expect(try #require(decision(mode: 0, token: [7], state: [3, 10, 16], oracle: [8])) == 5)
        #expect(try #require(decision(mode: 0, token: [7], state: [0, 16])) == 6)
        #expect(try #require(decision(mode: 0, token: [7], state: [16])) == 7)
        #expect(try #require(decision(mode: 0)) == 8)
    }

    @Test
    func bridgePostConsumptionNewlineActions() throws {
        #expect(try #require(decision(mode: 1, token: [8], state: [16])) == 1)
        #expect(try #require(decision(mode: 1, next: [10], state: [24])) == 9)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [9])) == 9)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [7, 9])) == 1)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [10])) == 9)
        #expect(try #require(decision(mode: 1, next: [10], oracle: [11, 12])) == 9)
        #expect(try #require(decision(mode: 1, next: [10])) == 1)
    }

    @Test
    func bridgeDeclaredTypeColonAfterBy() throws {
        #expect(try #require(decision(mode: 1, next: [2, 10], state: [7, 11])) == 1)
        #expect(try #require(decision(mode: 1, next: [2, 10], state: [7, 11, 20])) == 9)
        #expect(try #require(decision(mode: 1, next: [2, 10], state: [7])) == 9)
    }

    @Test
    func bridgeFinalProgressFallback() throws {
        #expect(try #require(decision(mode: 2)) == 11)
        #expect(try #require(decision(mode: 2, state: [15])) == 0)
        #expect(try #require(decision(mode: 2, oracle: [4])) == 0)
    }
}
#if canImport(Testing)
// BUG-047: a top-level (or class member) property initializer ending in an
// expression with several top-level `{ }` blocks (`if/else`, `else if` chains)
// used to lose everything after the first block, because `parseTail` split off
// a single `.block` CST node and stopped -- only `try`/`catch`/`finally`
// continuations were handled. The `else` branch never reached the property's
// CST, so `val v = if (c) { "yes" } else { "no" }` silently evaluated to
// undefined behaviour on the false path.
extension CompilerCoreTests {
    @Test func testTopLevelPropertyIfElseInitializerKeepsElseBranch() throws {
        let source = """
        val topLevelIf = if (1 > 2) { "yes" } else { "no" }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let property = try #require(topLevelProperty(named: "topLevelIf", in: ast, interner: ctx.interner))
        let initializerID = try #require(property.initializer)
        guard let initializerExpr = ast.arena.expr(initializerID),
              case let .ifExpr(_, _, elseExpr, _) = initializerExpr
        else {
            Issue.record("Expected property initializer to parse as an if expression.")
            return
        }
        #expect(elseExpr != nil)
    }

    @Test func testTopLevelPropertyElseIfChainInitializerKeepsAllBranches() throws {
        let source = """
        val chained = if (1 > 2) { 1 } else if (2 > 3) { 2 } else { 3 }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let property = try #require(topLevelProperty(named: "chained", in: ast, interner: ctx.interner))
        let initializerID = try #require(property.initializer)
        guard let initializerExpr = ast.arena.expr(initializerID),
              case let .ifExpr(_, _, outerElseID, _) = initializerExpr,
              let nestedID = outerElseID,
              let nestedExpr = ast.arena.expr(nestedID),
              case let .ifExpr(_, _, nestedElseID, _) = nestedExpr
        else {
            Issue.record("Expected property initializer to parse as a nested if/else-if expression.")
            return
        }
        #expect(nestedElseID != nil)
    }

    @Test func testClassMemberPropertyIfElseInitializerKeepsElseBranch() throws {
        let source = """
        class Holder {
            val member = if (1 > 2) { "yes" } else { "no" }
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let property = try #require(
            memberProperty(named: "member", ofClass: "Holder", in: ast, interner: ctx.interner)
        )
        let initializerID = try #require(property.initializer)
        guard let initializerExpr = ast.arena.expr(initializerID),
              case let .ifExpr(_, _, elseExpr, _) = initializerExpr
        else {
            Issue.record("Expected member property initializer to parse as an if expression.")
            return
        }
        #expect(elseExpr != nil)
    }

    @Test func testTopLevelPropertyTryCatchInitializerStillParses() throws {
        let source = """
        val guarded = try { 1 } catch (e: Exception) { 2 } finally { }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runFrontend(ctx)

        let ast = try #require(ctx.ast)
        let property = try #require(topLevelProperty(named: "guarded", in: ast, interner: ctx.interner))
        let initializerID = try #require(property.initializer)
        guard let initializerExpr = ast.arena.expr(initializerID),
              case let .tryExpr(_, catchClauses, finallyExpr, _) = initializerExpr
        else {
            Issue.record("Expected property initializer to parse as a try expression.")
            return
        }
        #expect(catchClauses.count == 1)
        #expect(finallyExpr != nil)
    }

    @Test func testTopLevelObjectLiteralPropertyInitializerKeepsByWhenAndObjectBody() throws {
        let source = """
        interface C { fun f(): String }
        object Impl : C { override fun f() = "OK" }
        val o = object : C by when (true) { else -> Impl } { fun own() = "own" }
        fun main() { println(o.f()) }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let parse0025 = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-PARSE-0025" }
        #expect(parse0025.isEmpty, "Expected the object literal and its delegate expression to stay in the property initializer.")

        let ast = try #require(ctx.ast)
        let property = try #require(topLevelProperty(named: "o", in: ast, interner: ctx.interner))
        #expect(property.delegateExpression == nil)
        let initializerID = try #require(property.initializer)
        guard case let .objectLiteral(_, objectDeclID?, _)? = ast.arena.expr(initializerID),
              case let .objectDecl(objectDecl)? = ast.arena.decl(objectDeclID)
        else {
            Issue.record("Expected the property initializer to contain a complete object literal.")
            return
        }

        let delegatedSupertype = try #require(objectDecl.superTypeEntries.first)
        let delegateExpressionID = try #require(delegatedSupertype.delegateExpression)
        guard case .whenExpr? = ast.arena.expr(delegateExpressionID) else {
            Issue.record("Expected the object literal's supertype delegate to remain a when expression.")
            return
        }
        #expect(objectDecl.memberFunctions.count == 1)
    }

    @Test(arguments: ["Impl", "make()", "when (true) { else -> Impl }"])
    func testObjectInterfaceDelegationStaysInsidePropertyInitializer(delegate: String) throws {
        let source = """
        interface C { fun f(): String }
        object Impl : C { override fun f() = "OK" }
        fun make(): C = Impl
        class Getter { operator fun getValue(thisRef: Any?, property: Any?): String = "property" }
        val actual by Getter()
        val item = object : C by \(delegate) { fun own() = "own" }
        class Wrapper { val member = object : C by Impl {} }
        val ordinary = object : C { override fun f() = "direct" }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let item = try #require(topLevelProperty(named: "item", in: ast, interner: ctx.interner))
        #expect(item.delegateExpression == nil)
        let initializer = try #require(item.initializer)
        guard case let .objectLiteral(_, declID?, _)? = ast.arena.expr(initializer),
              case let .objectDecl(objectDecl)? = ast.arena.decl(declID)
        else {
            Issue.record("Expected an object literal initializer.")
            return
        }
        let delegateID = try #require(objectDecl.superTypeEntries.first?.delegateExpression)
        switch (delegate, ast.arena.expr(delegateID)) {
        case ("Impl", .nameRef?), ("make()", .call?), ("when (true) { else -> Impl }", .whenExpr?):
            break
        default:
            Issue.record("Expected the original supertype delegate expression.")
        }
        #expect(objectDecl.memberFunctions.count == 1)

        let member = try #require(memberProperty(named: "member", ofClass: "Wrapper", in: ast, interner: ctx.interner))
        #expect(member.initializer != nil)
        #expect(member.delegateExpression == nil)
        let actual = try #require(topLevelProperty(named: "actual", in: ast, interner: ctx.interner))
        #expect(actual.initializer == nil)
        #expect(actual.delegateExpression != nil)
        let ordinary = try #require(topLevelProperty(named: "ordinary", in: ast, interner: ctx.interner))
        #expect(ordinary.initializer != nil)
        #expect(ordinary.delegateExpression == nil)
    }
}

@Suite
struct SubjectlessWhenTrailingLambdaTests {
    @Test
    func compilesTrailingLambdaCallAsSubjectlessWhenCondition() throws {
        let source = """
        internal interface List<T>

        internal fun <T> List<T>.any(predicate: (T) -> Boolean): Boolean = false

        internal typealias IntAdjustment = (List<Int>) -> Int

        internal val answer: IntAdjustment = { xs ->
            when {
                xs.any { it > 0 } -> 1
                else -> 0
            }
        }

        internal val parenthesizedAnswer: IntAdjustment = { xs ->
            when {
                xs.any({ it > 0 }) -> 1
                else -> 0
            }
        }

        internal val ifAnswer: IntAdjustment = { xs ->
            if (xs.any { it > 0 }) 1 else 0
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
@Suite struct SoftKeywordLabelTests {
    // KUU-1266: every reported keyword, plus remaining simpleIdentifier controls.
    static let names = [
        "inner", "data", "value", "lateinit", "open", "final", "abstract", "sealed",
        "enum", "annotation", "operator", "infix", "inline", "tailrec", "vararg",
        "const", "private", "public", "internal", "protected", "companion", "init",
        "field", "expect", "actual", "crossinline", "noinline", "reified", "out",
        "by", "where", "file", "property", "receiver", "param", "delegate", "catch",
        "finally", "external", "dynamic", "import", "constructor", "get", "set",
        "suspend", "override", "setparam", "context", "of", "header", "impl", "it",
        "ordinary", "`when`", "`label name`",
    ]

    @Test(arguments: names)
    func preservesDefinitionsAndReferences(name: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() {
            \(name)@ for (i in 1..3) { break@\(name) }
            \(name)@ while (true) { continue@\(name) }
            \(name)@ do { break@\(name) } while (false)
            val action = \(name)@{ return@\(name) 7 }
            visit \(name)@{ this@\(name) }
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let expected = name.replacingOccurrences(of: "`", with: "")
        let expressions = ast.arena.exprs
        // CST reconstruction can leave duplicate intermediate expressions in the arena.
        var labels: [Int: String] = [:]
        var jumps: [Int: String] = [:]
        for expression in expressions {
            switch expression {
            case let .forExpr(_, _, _, label?, range), let .whileExpr(_, _, label?, range),
                 let .doWhileExpr(_, _, label?, range), let .lambdaLiteral(_, _, label?, range):
                labels[range.start.offset] = ctx.interner.resolve(label)
            case let .breakExpr(label?, range), let .continueExpr(label?, range),
                 let .returnExpr(_, label?, range), let .thisRef(label?, range):
                jumps[range.start.offset] = ctx.interner.resolve(label)
            default:
                break
            }
        }
        #expect(labels.count == 5)
        #expect(labels.values.allSatisfy { $0 == expected })
        #expect(jumps.count == 5)
        #expect(jumps.values.allSatisfy { $0 == expected })
    }

    @Test(arguments: names)
    func preservesExpressionBodyLambda(name: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() =
            \(name)@{ return@\(name) 7 }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .expr(body, _) = function.body,
              case let .lambdaLiteral(_, _, label?, _) = ast.arena.expr(body) else {
            Issue.record("Expected a labeled lambda expression body")
            return
        }
        #expect(ctx.interner.resolve(label) == name.replacingOccurrences(of: "`", with: ""))
    }

    @Test func valueExpressionLabelsDoNotBecomeNameReferences() throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun box(): String {
            var s1 = (l1@ "s")
            val s2 = (l2@ if (l3@ true) s1 else null)
            return if (s2 == "s") "OK" else "fail"
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let labels = Set(["l1", "l2", "l3"].map(ctx.interner.intern))
        let labelReferences = ast.arena.exprs.compactMap { expression -> InternedString? in
            guard case let .nameRef(name, _) = expression, labels.contains(name) else { return nil }
            return name
        }
        #expect(labelReferences.isEmpty, "Expression labels must not remain as value references")
    }

    @Test(arguments: ["val", "var"], [false, true])
    func labelBeforeLocalPropertyKeepsItAsADeclaration(keyword: String, annotated: Bool) throws {
        let annotation = annotated ? #"@Suppress("UNUSED_VARIABLE") "# : ""
        let source = """
        fun test(): Int {
            x@ \(annotation)\(keyword) a = 1; return a
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = function.body,
              statements.count == 2,
              case let .localDecl(name, isMutable, _, _, _, _, _) = ast.arena.expr(statements[0]) else {
            Issue.record("Expected the labeled property to remain a local declaration")
            return
        }
        #expect(ctx.interner.resolve(name) == "a")
        #expect(isMutable == (keyword == "var"))
        #expect(ast.arena.expressionAnnotations(for: statements[0]).map(\.name) == (annotated ? ["Suppress"] : []))
    }

    @Test(arguments: ["catch", "finally"])
    func labelAfterTryIsANewStatement(name: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() {
            try {} catch (e: Exception) {} finally {}
            \(name)@ while (false) { break@\(name) }
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = function.body else {
            Issue.record("Expected a block body")
            return
        }
        #expect(statements.count == 2)
        guard let last = statements.last,
              case let .whileExpr(_, _, label?, _) = ast.arena.expr(last) else {
            Issue.record("Expected a labeled loop following try")
            return
        }
        #expect(ctx.interner.resolve(label) == name)
    }

    @Test(arguments: ["catch", "finally"])
    func jumpLabelDoesNotContinueNextStatement(name: String) throws {
        let (ast, ctx) = try buildASTModule(from: """
        fun test() {
            \(name)@ do {
                if (false) continue@\(name)
                break@\(name)
            } while (true)
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let function = try #require(topLevelFunction(named: "test", in: ast, interner: ctx.interner))
        guard case let .block(statements, _) = function.body,
              let loop = statements.first,
              case let .doWhileExpr(body, _, _, _) = ast.arena.expr(loop),
              case let .blockExpr(bodyStatements, last?, _) = ast.arena.expr(body),
              case let .breakExpr(label?, _) = ast.arena.expr(last) else {
            Issue.record("Expected a separate break after the labeled continue")
            return
        }
        #expect(bodyStatements.count == 1)
        #expect(ctx.interner.resolve(label) == name)
    }
}
#endif
