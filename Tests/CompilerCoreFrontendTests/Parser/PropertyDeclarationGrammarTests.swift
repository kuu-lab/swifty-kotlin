@testable import CompilerCore
import JVMFrontend
import Testing
@testable import CompilerTestSupport

@Suite
struct GenericExtensionPropertyDeclarationTests {
    @Test
    func nullableReceiverWithoutWhitespacePreservesPropertyNameAndType() throws {
        let (ast, ctx) = try buildASTModule(
            from: "class A\nvar A?.bar: Int",
            includeStdlib: false
        )
        try JVMSourceValidationPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let property = try #require(ast.files.flatMap(\.topLevelDecls).compactMap { id -> PropertyDecl? in
            guard case let .propertyDecl(value) = ast.arena.decl(id) else { return nil }
            return value
        }.first)
        #expect(ctx.interner.resolve(property.name) == "bar")
        guard let receiverRef = property.receiverType.flatMap({ ast.arena.typeRef($0) }),
              case let .named(path, arguments, nullable) = receiverRef else {
            Issue.record("Expected a nullable named extension receiver, got \(String(describing: property.receiverType))")
            return
        }
        #expect(path.map(ctx.interner.resolve) == ["A"])
        #expect(arguments.isEmpty)
        #expect(nullable)
    }

    @Test(arguments: [
        ("val <T> Box<T>.read: () -> T get() = { value }", 0),
        ("val <T : Any> Box<T>.read: () -> T get() = { value }", 1),
        ("val <T> Box<T>.read: () -> T where T : Any get() = { value }", 1),
    ])
    func genericPropertyHeadPreservesParametersAndGetter(_ declaration: String, expectedUpperBounds: Int) throws {
        let (ast, ctx) = try buildASTModule(from: "class Box<T>(val value: T)\n" + declaration, includeStdlib: false)
        try JVMSourceValidationPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let property = try #require(ast.files.flatMap(\.topLevelDecls).compactMap { id -> PropertyDecl? in
            guard case let .propertyDecl(value) = ast.arena.decl(id) else { return nil }
            return value
        }.first)
        #expect(ctx.interner.resolve(property.name) == "read")
        #expect(property.typeParams.count == 1)
        #expect(ctx.interner.resolve(property.typeParams[0].name) == "T")
        #expect(property.typeParams[0].upperBounds.count == expectedUpperBounds)
        #expect(property.receiverType != nil)
        #expect(property.initializer == nil)
        guard let typeRef = property.type.flatMap({ ast.arena.typeRef($0) }),
              case .functionType = typeRef, let getter = property.getter,
              case let .expr(expression, _) = getter.body,
              case .lambdaLiteral = ast.arena.expr(expression) else {
            Issue.record("Generic declaration must retain its function type and lambda getter")
            return
        }
    }

    @Test(arguments: [
        ("val <T> Box<T>.read: T where T : Any get() = value", true),
        ("val <T> Box<T>.read: T where T : Comparable<Pair<T, String>>, T : Marker get() = value", true),
        ("var <T> Box<T>.entry: T where T : Any get() = value; set(v) { value = v }", true),
        ("val <T> Box<T>.read: where get() = where()", true),
        ("val <T> Box<T>.read: where where T : Any get() = where()", true),
        ("val value: where = where()", true),
        ("val <T> Box<T>.read: T where get() = value", false),
        ("val <T> Box<T>.read: T where T get() = value", false),
        ("val <T> Box<T>.read: T where T :", false),
        ("val <T> Box<T>.read: T where , T : Any get() = value", false),
        ("val <T> Box<T>.read: T where T : Any,, T : Marker get() = value", false),
        ("val read: Int where T : Any get() = 1", false),
        ("class Box<T> { val read: T where T : Any get() = value }", false),
    ])
    func validatesJVMGenericPropertyWhereConstraints(declaration: String, accepted: Bool) throws {
        let ctx = makeContextFromSource(declaration, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(ctx)
        try JVMSourceValidationPhase().run(ctx)
        #expect(ctx.diagnostics.hasError == !accepted, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["where", "p.where"])
    func softKeywordWhereRemainsAPropertyType(_ type: String) throws {
        let (ast, ctx) = try buildASTModule(from: "package p\nclass where\nval value: \(type) = where()", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let property = try #require(ast.files.flatMap(\.topLevelDecls).compactMap { id -> PropertyDecl? in
            guard case let .propertyDecl(value) = ast.arena.decl(id) else { return nil }
            return value
        }.first)
        #expect(property.type != nil)
    }

    @Test(arguments: ["val <reified T> T.kind: (Any) -> Boolean inline get() = { it is T }", "val <reified T> T.kind: (Any) -> Boolean\n    inline get() = { it is T }"])
    func accessorInlineIsPreserved(_ declaration: String) throws {
        let (ast, ctx) = try buildASTModule(from: declaration, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let property = try #require(ast.files.flatMap(\.topLevelDecls).compactMap { id -> PropertyDecl? in
            guard case let .propertyDecl(value) = ast.arena.decl(id) else { return nil }
            return value
        }.first)
        #expect(property.getter?.isInline == true)
        #expect(property.allAccessorsAreInline)
        #expect(property.type != nil)
        #expect(property.initializer == nil)
    }

    @Test(arguments: [
        ("var A?.bar: Int", true),
        ("val pkg.A?.bar: Int get() = 1", true),
        ("val Box<A, B>?.bar: Int get() = 1", true),
        ("val A?.`when`: Int get() = 1", true),
        ("val A? .bar: Int get() = 1", true),
        ("val A.bar: Int get() = 1", true),
        ("val x: Int = a?.b", true),
        ("val A?.: Int get() = 1", false),
        ("val A?.bar?.baz: Int get() = 1", false),
        ("val A?.bar<T>: Int get() = 1", false),
        ("val A?.bar?: Int get() = 1", false),
        ("val A?.bar.: Int get() = 1", false),
    ])
    func validatesJVMNullableExtensionPropertyNames(source: String, accepted: Bool) throws {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(ctx)
        try JVMSourceValidationPhase().run(ctx)
        #expect(ctx.diagnostics.hasError == !accepted, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: ["inline", "p.inline", "() -> inline"])
    func softKeywordInlineRemainsAPropertyType(_ type: String) throws {
        let (ast, ctx) = try buildASTModule(from: "package p\nclass inline\nval value: \(type) get() = TODO()", includeStdlib: false)
        #expect(!ctx.diagnostics.hasError)
        let property = try #require(ast.files.flatMap(\.topLevelDecls).compactMap { id -> PropertyDecl? in
            guard case let .propertyDecl(value) = ast.arena.decl(id) else { return nil }
            return value
        }.first)
        #expect(property.type != nil)
        #expect(property.getter?.isInline != true)
    }

    @Test(arguments: ["Any inline", "Any @A", "@A Any @A", "@A @A Any @A"])
    func whereBoundsKeepTypeAnnotationsAndExcludeAccessorModifiers(_ bound: String) throws {
        let (ast, ctx) = try buildASTModule(
            from: "annotation class A\nclass Box<T>(val value: T)\nval <T> Box<T>.read: T where T : \(bound) get() = value",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let property = try #require(ast.files.flatMap(\.topLevelDecls).compactMap { id -> PropertyDecl? in
            guard case let .propertyDecl(value) = ast.arena.decl(id) else { return nil }
            return value
        }.first)
        #expect(property.typeParams.first?.upperBounds.count == 1)
        #expect(property.getter != nil)
    }
}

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
    func directSemicolonFiltersRetainDistinctNestedGroups() throws {
        let lexed = lex("prefix ; A ; ; ( B ; C ) ; { D ; E } ; F ;")
        let tokens = lexed.tokens.dropFirst().dropLast()
        let semicolons = tokens.filter { $0.kind == .symbol(.semicolon) }
        try #require(semicolons.count == 8)
        let delegate = try #require(LeanParser.filterDelegateExpressionSemicolons(tokens, diagnostics: lexed.diagnostics))
        let topLevel = try #require(LeanParser.filterTopLevelSemicolons(tokens, diagnostics: lexed.diagnostics))
        #expect(delegate.filter { $0.kind == .symbol(.semicolon) }.map(\.range) == [semicolons[3].range, semicolons[5].range])
        #expect(topLevel.filter { $0.kind == .symbol(.semicolon) }.map(\.range) == [semicolons[5].range])
        let otherKinds = tokens.filter { $0.kind != .symbol(.semicolon) }.map(\.kind)
        #expect(delegate.filter { $0.kind != .symbol(.semicolon) }.map(\.kind) == otherKinds)
        #expect(topLevel.filter { $0.kind != .symbol(.semicolon) }.map(\.kind) == otherKinds)
        #expect(LeanParser.filterDelegateExpressionSemicolons(tokens.prefix(0), diagnostics: lexed.diagnostics)?.isEmpty == true)
        #expect(LeanParser.filterTopLevelSemicolons(tokens.prefix(0), diagnostics: lexed.diagnostics)?.isEmpty == true)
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

    @Test(arguments: [
        ("var value = 1\nget", true),
        ("class Probe { var value = 1\nget\n}", true),
        ("interface Probe { val value: Int\nget }", true),
        ("annotation class Inject\nclass Probe { var value = 1\n@Inject get\n}", true),
        ("annotation class `get`\nclass Probe { var value = 1\n@`get` get\n}", true),
        ("class Probe { var value = 1\nget\nset\n}", true),
        ("class Probe { var value = 1\nget; fun next() = 2\n}", true),
        ("class Probe { var value = 1\nget\nfun next() = 2\n}", true),
        ("class Probe { var value = 1\nget() = 1\n}", true),
        ("class Probe { var value = 1\nget(): Int { return 1 }\n}", true),
        ("class Probe { var value = 1\nset\n}", true),
        ("class Probe { var value = 1\nget = 2\n}", false),
        ("class Probe { var value = 1\nget: Int\n}", false),
        ("class Probe { var value = 1\nget { return 1 }\n}", false),
        ("class Probe { var value = 1\nget(\n}", false),
        ("class Probe { var value = 1\nget next\n}", false),
    ])
    func validatesJVMBodylessPropertyGetters(source: String, accepted: Bool) throws {
        let ctx = makeContextFromSource(source, emit: .jvmJar, includeStdlib: false)
        try LexPhase().run(ctx)
        try JVMSourceValidationPhase().run(ctx)
        #expect(ctx.diagnostics.hasError == !accepted, "\(ctx.diagnostics.diagnostics)")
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
