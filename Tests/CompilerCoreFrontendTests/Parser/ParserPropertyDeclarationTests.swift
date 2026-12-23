@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ParserPropertyDeclarationTests {}

extension ParserPropertyDeclarationTests {

    @Test
    func delegateSemicolonsPreserveBlockStatementsAndClassBody() throws {
        let (ast, context) = try buildASTModule(
            from: "class Box : I by if (ready) { first(); second() } else { third() } { fun member() = 1 }",
            includeStdlib: false
        )
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let delegate = try #require(box.superTypeEntries.first?.delegateExpression)
        guard case let .ifExpr(_, thenExpr, _, _) = ast.arena.expr(delegate),
              case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(thenExpr)
        else {
            Issue.record("Expected an if expression with a block in the delegate")
            return
        }
        #expect(statements.count + (trailingExpr == nil ? 0 : 1) == 2)
        #expect(box.memberFunctions.count == 1)
        assertExpectedDiagnostics([], in: context)
    }

    @Test
    func delegateSemicolonLeavesFollowingClassSeparate() throws {
        let (ast, context) = try buildASTModule(
            from: "class Box(d: I) : I by d; class Next", includeStdlib: false
        )
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let expression = try #require(box.superTypeEntries.first?.delegateExpression)
        guard case let .nameRef(name, _) = ast.arena.expr(expression) else {
            Issue.record("Expected a reference to the delegate")
            return
        }
        #expect(context.interner.resolve(name) == "d")
        #expect(firstClassDecl(named: "Next", in: ast, interner: context.interner) != nil)
        assertExpectedDiagnostics([], in: context)
    }

}

#if canImport(Testing)
extension ParserPropertyDeclarationTests {

    @Test
    func explicitBackingFieldsStayWithTheirOwnProperties() throws {
        let (ast, ctx) = try buildASTModule(from: """
        val inferred: Int
            field = 1
        val typed: Int
            field: Int = 2
        val ordinary: Int = 3
        """, includeStdlib: false)

        for name in ["inferred", "typed"] {
            let property = try #require(topLevelProperty(named: name, in: ast, interner: ctx.interner))
            let field = try #require(property.explicitBackingField)
            #expect(field.initializer != nil)
        }
        let ordinary = try #require(topLevelProperty(named: "ordinary", in: ast, interner: ctx.interner))
        #expect(ordinary.explicitBackingField == nil)
        #expect(ctx.diagnostics.diagnostics.isEmpty)
    }
}
#endif

#if canImport(Testing)
extension ParserPropertyDeclarationTests {

    @Test(arguments: [
        (".other", true),
        ("?.other", true),
        ("?: 2", true),
        ("&& other", true),
        ("|| other", true),
        ("as Any", true),
        ("+ 2", false),
        ("- 2", false),
    ])
    func leadingNewlineContinuationInPropertyTail(suffix: String, continues: Bool) throws {
        let firstLine = "val sample = 1"
        let source = firstLine + "\n" + suffix
        let parsed = parse(source)
        let property = try #require(parsed.arena.nodes.first { $0.kind == .propertyDecl })

        #expect(property.range.end.offset == (continues ? source.utf8.count : firstLine.utf8.count))
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }

}
#endif

#if canImport(Testing)
extension ParserPropertyDeclarationTests {
    @Test(arguments: [
        ("@A @pkg.Tag(1) private inline get(): List<T> = x", false, true),
        ("@A inline set(v) {}", false, true),
        ("private @A set", true, false),
        ("@A @field: , set", true, false),
        ("@A(1 get() = x", true, false),
        ("@A<T get() = x", true, false),
        ("get", true, true),
        ("get", false, false),
        ("private get", false, false),
        ("set;", true, true),
        ("set}", false, false),
        ("public inline set}", false, true),
        ("internal set\nnext", false, true),
        ("protected set next", false, false),
        ("inline set", false, false),
        ("get(): = x", false, true),
        ("get(): T\nfun next() = 1", true, false),
        ("get(): List<\nfun T> = x", false, true),
        ("`get`() = x", true, false),
    ])
    func propertyAccessorLookaheadContracts(source: String, allowsBodyless: Bool, accepts: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(parser.isPropertyAccessorStart(allowsBodyless: allowsBodyless) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func propertyAccessorLookaheadBudgetAndDeclarationEffects() {
        for (head, length, tail) in [("get(", 62, ") = x"), ("get(): ", 60, " = x")] {
            for delta in [0, 1] {
                let lexed = lex(head + String(repeating: "T ", count: length + delta) + tail)
                let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
                #expect(parser.isPropertyAccessorStart(allowsBodyless: false) == (delta == 0))
            }
        }
        let lexed = lex("get(): T\n@A fun next() = 1")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        #expect(!parser.isPropertyAccessorStart(allowsBodyless: false))
        #expect(parser.genuineDeclarationLookahead == [5: true, 7: true])
        #expect(parser.diagnostics.diagnostics.isEmpty)

        let long = lex("get(): T\n" + String(repeating: "private ", count: KotlinParser.declarationLookaheadWorkLimit)
            + "fun next() = 1")
        let bounded = KotlinParser(tokens: long.tokens, interner: long.interner, diagnostics: long.diagnostics)
        #expect(!bounded.isPropertyAccessorStart(allowsBodyless: false))
        #expect(bounded.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007"])
        #expect(bounded.diagnostics.diagnostics.first?.primaryRange
            == long.tokens[5 + KotlinParser.declarationLookaheadWorkLimit].range)
    }
}
#endif

#if canImport(Testing)
extension ParserPropertyDeclarationTests {
    @Test(arguments: [
        ("get() = x", true),
        ("Int set(v) {}", true),
        ("Int get(nested(x)): T", true),
        ("get((x): T", false),
        ("get() next = x", false),
        ("get()", false),
        ("get next() = x", false),
        ("a.get() {}", false),
        ("a?.get() {}", false),
        ("a::get() {}", false),
        ("= get() {}", false),
        (", set(v) {}", false),
        ("(get() {}", false),
        ("{ set(v) {}", false),
        ("[ get() {}", false),
        ("return get() {}", false),
        ("context get() {}", false),
        ("get set(v) {}", false),
        ("a.get() {}; T get() = value", true),
        ("`get`() = x", false),
    ])
    func propertyTailAccessorContracts(source: String, accepts: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        let children = propertyTailChildren(parser, tokens: Array(lexed.tokens.dropLast()), interleave: true)
        let last = parser.lastConsumedToken
        #expect(parser.propertyTailContainsAccessorHeader(children) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == last)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func propertyTailAccessorUsesUnboundedMatchingParentheses() {
        let depth = KotlinParser.declarationLookaheadWorkLimit + 1
        let prefix = "get" + String(repeating: "(", count: depth) + "x"
        for missing in [0, 1] {
            let lexed = lex(prefix + String(repeating: ")", count: depth - missing) + " = x")
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            let children = propertyTailChildren(parser, tokens: Array(lexed.tokens.dropLast()), interleave: false)
            #expect(parser.propertyTailContainsAccessorHeader(children) == (missing == 0))
        }
    }

    private func propertyTailChildren(
        _ parser: KotlinParser, tokens: [Token], interleave: Bool
    ) -> [SyntaxChild] {
        let node = parser.arena.appendNode(kind: .statement, range: parser.invalidRange, [])
        return tokens.flatMap { token -> [SyntaxChild] in
            let child = SyntaxChild.token(parser.arena.appendToken(token))
            return interleave ? [.node(node), .token(TokenID(rawValue: -1)), child] : [child]
        }
    }
}
#endif
