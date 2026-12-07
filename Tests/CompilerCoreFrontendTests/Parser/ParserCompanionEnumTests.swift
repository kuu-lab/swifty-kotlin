@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("@A @pkg.Tag<T>(1) RED", true),
        ("@A @B `context`", true),
        ("@A get", true),
        ("@A context", false),
        ("@A private fun declared()", false),
        ("@A , RED", false),
        ("@A @field: , RED", false),
        ("@A @B( [1] RED", false),
        ("@A @B<T RED", false),
        ("@A @B", false),
        ("RED", false),
    ])
    func annotatedEnumEntryLookaheadContracts(source: String, accepts: Bool) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.lastConsumedToken = parser.stream.advance()
        #expect(LeanParser.enumEntryStartsAfterLeadingAnnotations(parser) == accepts)
        #expect(parser.stream.index == 1)
        #expect(parser.lastConsumedToken == lexed.tokens[0])
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func annotatedEnumEntriesAndFollowingMembersStaySeparate() {
        let parsed = parse("""
        enum class Color {
            @A @B(1) RED,
            @pkg.C GREEN;
            @D fun channel() = 1
        }
        """)
        #expect(parsed.arena.nodes.filter { $0.kind == .enumEntry }.count == 2)
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == 1)
        #expect(parsed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct CompanionAfterBodylessFunctionTests {
    @Test(arguments: [
        ("abstract class Host", "abstract fun dropAll()", "companion object"),
        ("abstract class Host", "abstract fun dropAll()", "companion object Named"),
        ("abstract class Host", "abstract fun dropAll()", "companion\nobject"),
        ("abstract class Host", "abstract fun dropAll(): Unit", "companion object"),
        ("interface Host", "fun dropAll()", "companion object"),
        ("interface Host", "fun dropAll(): Unit", "companion object Named"),
    ])
    func bodylessFunctionKeepsFollowingCompanion(owner: String, function: String, header: String) throws {
        let source = """
        \(owner) {
            \(function)
            \(header) { const val ERROR_SEPARATOR = 7 }
        }
        """
        let parsed = parse(source)
        let functionNode = try #require(parsed.arena.nodes.first { $0.kind == .funDecl })
        let objectNode = try #require(parsed.arena.nodes.first { $0.kind == .objectDecl })
        #expect(parsed.diagnostics.diagnostics.isEmpty, "\(parsed.diagnostics.diagnostics)")
        #expect(functionNode.range.end.offset <= objectNode.range.start.offset)

        let context = try semaContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let sema = try #require(context.sema)
        let host = try #require(context.symbol("Host"))
        let companion = try #require(sema.symbols.companionObjectSymbol(for: host))
        let companionName = try #require(sema.symbols.symbol(companion)).fqName
        let property = sema.symbols.lookup(fqName: companionName + [context.interner.intern("ERROR_SEPARATOR")])
        #expect(property != nil)
        let method = try #require(context.symbol("Host.dropAll"))
        #expect(sema.symbols.functionSignature(for: method)?.returnType == sema.types.unitType)
    }

    @Test(arguments: [
        "fun companion(): Int = 4\nfun call(): Int = companion()",
        "fun companion(): Int = 4\nfun call(): Int {\n return companion()\n}",
        "fun companion(): Int = 4\nfun call(): Int =\n companion()",
        "fun companion(): Int = 4\nfun call(): Int = if (true)\n companion()\nelse 0",
    ])
    func companionIdentifierCallsRemainExpressions(source: String) throws {
        let context = try semaContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        #expect(!ast.arena.decls.contains { declaration in
            if case .objectDecl = declaration { return true }
            return false
        })
    }

    @Test(arguments: [
        "abstract fun dropAll()", "abstract fun dropAll(): Unit",
        "abstract fun <T> dropAll() where T: Any",
    ])
    func sameLineCompanionTerminatesFunctionHeader(function: String) throws {
        let source = "abstract class Host { \(function) companion object { const val ERROR_SEPARATOR = 7 } }"
        let context = try semaContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        _ = try #require(context.sema)
        #expect(context.symbol("Host.Companion.ERROR_SEPARATOR") != nil)
    }

    @Test(arguments: ["companion", "@Mark companion", "Outer.companion", "@Mark Outer.companion"])
    func companionTypeNameRemainsInFunctionSignature(type: String) throws {
        let parsed = parse("""
        class companion
        class Outer { class companion }
        annotation class Mark
        abstract class Host {
            abstract fun value(): \(type)
            object Token
        }
        """)
        #expect(parsed.diagnostics.diagnostics.isEmpty, "\(parsed.diagnostics.diagnostics)")
        let index = try #require(parsed.arena.nodes.firstIndex { $0.kind == .funDecl })
        let tokens = parsed.arena.children(of: NodeID(rawValue: Int32(index))).compactMap { child -> TokenKind? in
            guard case let .token(id) = child else { return nil }
            return parsed.arena.token(id)?.kind
        }
        #expect(tokens.contains(.keyword(.companion)))
        let objectIndex = try #require(parsed.arena.nodes.firstIndex { $0.kind == .objectDecl })
        let objectTokens = parsed.arena.children(of: NodeID(rawValue: Int32(objectIndex))).compactMap { child -> TokenKind? in
            guard case let .token(id) = child else { return nil }
            return parsed.arena.token(id)?.kind
        }
        #expect(!objectTokens.contains(.keyword(.companion)))
    }

    @Test
    func infixCompanionWithObjectArgumentRemainsExpression() throws {
        let source = """
        infix fun Int.companion(other: Any): Int = this
        fun call(): Int = 1 companion object {}
        """
        let context = try semaContext(from: source, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func expectActualFactoryPreservesCompanionConstant() throws {
        try withTemporaryFiles(contents: [
            """
            expect open class Lockable()
            abstract class Factory : Lockable() {
                abstract fun dropAll()
                companion object { const val ERROR_SEPARATOR = 7 }
            }
            """,
            "actual open class Lockable actual constructor()",
        ]) { paths in
            let context = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(context)
            #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
            _ = try #require(context.sema)
            #expect(context.symbol("Factory.Companion.ERROR_SEPARATOR") != nil)
        }
    }
}

@Suite
struct CompanionBlockParsingTests {
    @Test(arguments: [
        ("companion { fun f() = 1 }", 1, 0),
        ("companion\n{ fun f() = 1\nval value = 2 }", 1, 1),
        ("companion { fun f() = 1; fun g() = 2 }", 2, 0),
    ])
    func companionBlockMembersParseWithoutRecovery(
        body: String,
        expectedFunctions: Int,
        expectedProperties: Int
    ) {
        let parsed = parse("class C { \(body) }")

        #expect(parsed.diagnostics.diagnostics.isEmpty, "\(parsed.diagnostics.diagnostics)")
        #expect(parsed.arena.nodes.filter { $0.kind == .funDecl }.count == expectedFunctions)
        #expect(parsed.arena.nodes.filter { $0.kind == .propertyDecl }.count == expectedProperties)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("Named", true), ("`when`", true), ("get", true), ("private", true), ("enum", true),
        ("reified", true), ("import", true), ("fun", false), ("when", false), ("", false),
    ])
    func companionObjectNamePreservesContextualKeywords(source: String, expected: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        #expect(LeanParser.isCompanionObjectName(parser, kind: parser.stream.peek().kind) == expected)
        #expect(!LeanParser.isCompanionObjectName(parser, kind: .softKeyword(.when)))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct CompanionObjectNameBoundaryTests {
    @Test(arguments: [
        "object Token", "class Token", "interface Token", "fun token() = 2",
        "val token = 2", "var token = 2",
    ])
    func unnamedBodylessCompanionPreservesFollowingDeclaration(declaration: String) throws {
        let parsed = parse("class Host {\n    companion object\n    \(declaration)\n}")
        let companionIndex = try #require(parsed.arena.nodes.firstIndex { $0.kind == .objectDecl })
        let companionID = NodeID(rawValue: Int32(companionIndex))
        let headerTokens = parsed.arena.children(of: companionID).compactMap { child -> TokenKind? in
            guard case let .token(id) = child else { return nil }
            return parsed.arena.token(id)?.kind
        }
        let blockIndex = try #require(parsed.arena.nodes.firstIndex { $0.kind == .block })
        let members = parsed.arena.children(of: NodeID(rawValue: Int32(blockIndex))).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }

        #expect(parsed.diagnostics.diagnostics.isEmpty)
        #expect(headerTokens == [.keyword(.companion), .keyword(.object)])
        #expect(members.count == 2)
        #expect(members.first == companionID)
    }

    @Test(arguments: [
        ("", ""), (" {}", ""), (" Named", "Named"), ("\nNamed", "Named"),
        ("\n`object`", "object"), ("\n`when`", "when"), ("\nget", "get"),
        ("\ncontext", "context"), ("\ndata", "data"), ("\ncompanion", "companion"),
        ("\nimport", "import"), ("\nconstructor", "constructor"),
    ])
    func companionAndNestedObjectRetainTheirASTNames(header: String, name: String) throws {
        let ctx = makeContextFromSource("class Host {\n    companion object\(header)\n    object Token\n}")
        try runFrontend(ctx)
        let ast = try #require(ctx.ast)
        let host = try #require(firstClassDecl(named: "Host", in: ast, interner: ctx.interner))
        let companionID = try #require(host.companionObject)
        guard case let .objectDecl(companion)? = ast.arena.decl(companionID) else {
            Issue.record("Expected a companion object declaration")
            return
        }
        let tokenID = try #require(host.nestedObjects.first)
        guard case let .objectDecl(token)? = ast.arena.decl(tokenID) else {
            Issue.record("Expected a nested object declaration")
            return
        }

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        #expect(ctx.interner.resolve(companion.name) == name)
        #expect(companion.modifiers.contains(.companion))
        #expect(host.nestedObjects.count == 1)
        #expect(ctx.interner.resolve(token.name) == "Token")
    }

    @Test(arguments: [
        ("companion object\nobject Token", "Companion"),
        ("companion object {}\nobject Token", "Companion"),
        ("companion object Named\nobject Token", "Named"),
        ("object Token\ncompanion object", "Companion"),
    ])
    func companionAndNestedObjectTypesResolve(members: String, name: String) throws {
        let ctx = try semaContext(from: """
        class Host { \(members) }
        fun Host.\(name).first(): Int = 1
        fun Host.Token.second(): Int = 2
        fun firstTyped(value: Host.\(name)): Int = 1
        fun secondTyped(value: Host.Token): Int = 2
        """)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.lookup(fqName: ["Host", name].map(ctx.interner.intern)) != nil)
        #expect(ctx.symbol("Host.Token") != nil)
    }

    @Test
    func unknownQualifiedObjectTypeIsStillRejected() throws {
        let ctx = try semaContext(from: """
        class Host { object Token }
        fun Host.Missing.identify(): Int = 1
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0025", atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0025" && $0.message.contains("Missing")
        })
    }

    @Test
    func originalNestedReceiverConformanceProgramResolves() throws {
        // Unmodified JetBrains/kotlin v2.3.10 fixture (Apache-2.0), commit
        // 679366a83f99851b42f64795f10ed803ff011c73, compiler/testData/codegen/box/
        // extensionFunctions/extensionFunctionWithNestedReceiver.kt.
        let ctx = try semaContext(from: """
        class A {
            class B
            companion object
            object C
            inner class D
        }

        fun A.B.foo(): Boolean {
            return true
        }

        fun A.Companion.foo(): Boolean {
            return true
        }

        fun A.C.foo(): Boolean {
            return true
        }

        fun A.D.foo(): Boolean {
            return true
        }

        fun box(): String {
            return if (A.B().foo() && A.foo() && A.C.foo() && A().D().foo()) "OK" else "fail"
        }
        """)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct EnumBodyLeanParityTests {
    @Test(arguments: [
        "{ FIRST(1), @Tag SECOND(2) { fun label() = 2 }; companion object { fun count() = 2 }; init { count() }; compute() }",
        "{ A, B; private val count = 1; companion object { fun count() = 2 } }",
        "{ A } trailing",
        "{ A, @Tag B(1); companion object { fun count() = 2 }",
    ])
    func enumBodyDispatchMatchesLegacySwift(source: String) {
        let lean = enumBodySnapshot(source, useLegacySwiftDispatch: false)
        let legacy = enumBodySnapshot(source, useLegacySwiftDispatch: true)
        #expect(lean == legacy, Comment(rawValue: source.debugDescription))
    }

    @Test
    func semicolonEndsEntriesAndDispatchDoesNotMoveTheCursor() throws {
        let lexed = lex("; AFTER")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        let separator = try #require(LeanParser.enumBodyDispatch(parser, entryListEnded: false))
        #expect(separator.action == .separator)
        #expect(separator.entryListEnded)
        #expect(parser.stream.index == 0)

        _ = parser.stream.advance()
        let statement = try #require(LeanParser.enumBodyDispatch(parser, entryListEnded: separator.entryListEnded))
        #expect(statement.action == .statement)
        #expect(statement.entryListEnded)
        #expect(parser.stream.index == 1)
    }

    @Test(arguments: [
        ("}", LeanParser.EnumBodyAction.close),
        ("", LeanParser.EnumBodyAction.eof),
    ])
    func closeAndEOFDispatchLeaveRecoveryToSwift(source: String, expected: LeanParser.EnumBodyAction) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let decision = try #require(LeanParser.enumBodyDispatch(parser, entryListEnded: false))

        #expect(decision.action == expected)
        #expect(parser.stream.index == 0)
    }

    private struct EnumBodySnapshot: Equatable {
        let root: SyntaxNode
        let nodes: [SyntaxNode]
        let children: [SyntaxChild]
        let tokens: [Token]
        let parserIndex: Int
        let nextToken: TokenKind
        let diagnostics: [String]
    }

    private func enumBodySnapshot(_ source: String, useLegacySwiftDispatch: Bool) -> EnumBodySnapshot {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let root = useLegacySwiftDispatch
            ? parseEnumBodyWithLegacySwiftDispatch(parser)
            : parser.parseEnumBody()
        return EnumBodySnapshot(
            root: parser.arena.node(root),
            nodes: parser.arena.nodes,
            children: parser.arena.children,
            tokens: parser.arena.tokens,
            parserIndex: parser.stream.index,
            nextToken: parser.stream.peek().kind,
            diagnostics: lexed.diagnostics.diagnostics.map {
                "\($0.code)|\($0.severity)|\($0.message)|\(String(describing: $0.primaryRange))"
            }
        )
    }
}

private func parseEnumBodyWithLegacySwiftDispatch(_ parser: KotlinParser) -> NodeID {
    var children: [SyntaxChild] = []
    var range = RangeAccumulator()
    guard parser.consumeIfSymbol(.lBrace, into: &children, range: &range) else {
        return parser.arena.appendNode(kind: .block, range: range.value ?? parser.invalidRange, children)
    }

    var entryListEnded = false
    var closed = false
    while !parser.stream.atEOF() {
        let token = parser.stream.peek()
        if case .symbol(.rBrace) = token.kind {
            _ = parser.consumeToken(into: &children, range: &range)
            closed = true
            break
        }

        if LeanParser.enumBodyStartsDeclaration(parser) {
            children.append(.node(parser.parseDeclaration()))
            continue
        }
        if !entryListEnded,
           parser.isIdentifierLike(token.kind) || LeanParser.enumEntryStartsAfterLeadingAnnotations(parser)
        {
            children.append(.node(parser.parseEnumEntryDeclaration()))
            continue
        }
        if token.kind == .symbol(.comma) || token.kind == .symbol(.semicolon) {
            if token.kind == .symbol(.semicolon) {
                entryListEnded = true
            }
            _ = parser.consumeToken(into: &children, range: &range)
            continue
        }
        children.append(.node(parser.parseStatement(inBlock: true)))
    }

    if !closed {
        parser.reportUnclosedBlock(lastRange: range.value)
    }
    return parser.arena.appendNode(kind: .block, range: range.value ?? parser.invalidRange, children)
}

extension TypeArgumentsLeanParityTests {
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

@Suite
struct EnumHeaderScanLeanTests {
    private func parseMembers(_ source: String) -> (kinds: [SyntaxKind], diagnostics: DiagnosticEngine, interner: StringInterner) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        let (arena, root) = parser.parseFile()
        let declarations = arena.children(of: root).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }
        guard let declaration = declarations.first else {
            return ([], lexed.diagnostics, lexed.interner)
        }
        let body = arena.children(of: declaration).compactMap { child -> NodeID? in
            guard case let .node(id) = child, arena.node(id).kind == .block else { return nil }
            return id
        }.first
        guard let body else {
            return ([], lexed.diagnostics, lexed.interner)
        }
        let members = arena.children(of: body).compactMap { child -> NodeID? in
            guard case let .node(id) = child else { return nil }
            return id
        }
        return (members.map { arena.node($0).kind }, lexed.diagnostics, lexed.interner)
    }

    @Test
    func plainEnumEntriesParse() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E { A, B }")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(kinds == [.enumEntry, .enumEntry])
    }

    @Test
    func delegationByObjectLiteralBodyIsNotEnumBody() throws {
        // The braces of the object literal are delegate content; the enum body follows.
        let (kinds, diagnostics, _) = parseMembers("enum class E : I by object : I {} { A, B }")
        #expect(kinds == [.enumEntry, .enumEntry])
    }

    @Test
    func delegationByWhenBraceContinuesDelegate() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E : I by when (x) { else -> obj } { A }")
        #expect(kinds == [.enumEntry])
    }

    @Test
    func bracesInsideDelegationTypeArgumentsDoNotEndHeader() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E : I<out X> { A, B }")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(kinds == [.enumEntry, .enumEntry])
    }

    @Test
    func bracesInsideLambdaArgumentDoNotEndHeader() throws {
        let (kinds, diagnostics, _) = parseMembers("enum class E : I by lazy({ obj }) { A }")
        #expect(kinds == [.enumEntry])
    }

    @Test
    func commaSeparatedSupertypesEndAtBraceBy() throws {
        // After a comma a brace is the enum body, not a delegate continuation.
        let (kinds, diagnostics, _) = parseMembers("enum class E : J, I { A }")
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(kinds == [.enumEntry])
    }
}
