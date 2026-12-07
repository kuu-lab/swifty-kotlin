@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [(":", true), ("?.", true), ("->", true), ("in", true), ("out", true), ("=", false), ("", false)])
    func typeNameStartAcceptsKotlinHeaderTokens(source: String, expected: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        #expect(LeanParser.canStartTypeName(parser, after: parser.stream.peek().kind) == expected)
        #expect(!LeanParser.canStartTypeName(parser, after: nil))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("", false, false, 0),
        ("foo.bar", false, false, 3),
        ("foo.*", true, false, 3),
        ("foo.*", false, false, 2),
        ("*", true, true, 1),
        ("*", false, true, 0),
        ("\n*", true, true, 1),
        ("foo\n.*", true, true, 1),
        ("foo.\nbar", false, false, 2),
        ("\nfoo.bar", false, false, 3),
        ("foo as Alias", true, true, 1),
        ("foo as Alias", false, false, 1),
        ("as Alias", true, true, 0),
        ("foo.`as`", true, true, 3),
        ("foo\nval next", false, false, 1),
        ("\nprivate next", false, false, 0),
        ("\nprivate@ next", false, false, 1),
        ("import", false, false, 1),
        ("\nimport", false, false, 0),
        ("foo }", true, true, 1),
        ("foo.\n*", true, true, 2),
    ])
    func qualifiedPathLeavesBoundary(source: String, allowWildcard: Bool, stopAtAs: Bool, consumed: Int) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        #expect(LeanParser.qualifiedPathCount(parser, allowImportWildcard: allowWildcard, stopAtAs: stopAtAs) == consumed)
        #expect(parser.stream.index == 0)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test
    func supertypeConstructorCommasStayInsideCallsAndObjectHeaders() {
        let lexed = lex("by factory(1, 2), object : A, B {}, last")
        let tokens = lexed.tokens.dropFirst().dropLast()
        let ranges = LeanParser.supertypeConstructorArgumentRanges(tokens, diagnostics: lexed.diagnostics)
        #expect(ranges == [1..<7, 8..<15, 16..<17])
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func supertypeConstructorReportsEmptyArgumentsAtTheirCommas() throws {
        let source = "class Box : Base(,1,,2,)"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        #expect(box.superTypeEntries.first?.constructorArgs.count == 2)
        assertExpectedDiagnostics([.error("KSWIFTK-PARSE-0022", containing: "Expected an argument.", count: 2)],
                                  in: context)
        let commas = source.utf8.enumerated().compactMap { $0.element == UInt8(ascii: ",") ? $0.offset : nil }
        let reported = context.diagnosticsWithCode("KSWIFTK-PARSE-0022").compactMap { $0.primaryRange?.start.offset }
        #expect(reported == [commas[0], commas[2]])
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("Parent<(Int) -> String>", false, 0),
        ("(Int) -> String", false, 0),
        ("Parent<Int>.(String) -> Unit", false, 0),
        ("Parent<(Int) -> String>()", true, 0),
        ("Parent<(Int) -> String>(factory(1))", true, 1),
    ])
    func supertypeConstructorTailStartsAfterTheCompleteType(
        type: String, hasCall: Bool, argumentCount: Int
    ) throws {
        let (ast, context) = try buildASTModule(from: "class Box : \(type)", includeStdlib: false)
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let entry = try #require(box.superTypeEntries.first)
        #expect(box.superTypeEntries.count == 1)
        #expect(entry.hasConstructorCallSyntax == hasCall)
        #expect(entry.constructorArgs.count == argumentCount)
        assertExpectedDiagnostics([], in: context)
    }

    @Test
    func supertypeConstructorTailRequiresOuterCloseAndSemicolonSuffix() {
        let valid = lex("Parent ((value));;")
        let tail = valid.tokens.dropFirst().dropLast()
        #expect(LeanParser.scanSupertypeConstructorTail(tail, diagnostics: valid.diagnostics) ==
                .call(arguments: 2..<5))
        for source in ["Parent ((value)", "Parent () -> Unit", "Parent ;", "Parent () ; value"] {
            let invalid = lex(source)
            #expect(LeanParser.scanSupertypeConstructorTail(
                invalid.tokens.dropFirst().dropLast(), diagnostics: invalid.diagnostics
            ) == nil)
        }
    }
}

@Suite
struct WhereClauseLeanTests {
    @Test(arguments: [
        "class Box<T> where T : Any {}",
        "class Box<where> {}",
        "class Box<T> { fun where() {} }",
        "class where",
        "class Box<T> where T : Comparable<Pair<T, String>>",
    ])
    func whereClauseStartMatchesPreviousSwiftScan(source: String) {
        let lexed = lex(source)
        let expected = previousSwiftWhereClauseStart(in: lexed.tokens)
        let actual = LeanParser.findWhereKeywordIndex(in: lexed.tokens, diagnostics: lexed.diagnostics)

        #expect(lexed.diagnostics.diagnostics.isEmpty)
        #expect(actual == expected, Comment(rawValue: source.debugDescription))
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        "class Box<T> where T : Comparable<Pair<T, List<Int>>>, T : Any { val value: T }",
        "class Box<T> where T : (Int, List<String>) -> Map<String, Pair<T, Int>>, T : Any; class Next",
        "class Box<T> where T : Comparable<T> = invalid",
        "class Box<T> where T : Comparable<Pair<Int, String>>",
    ])
    func whereClauseBoundStopsMatchPreviousSwiftScan(source: String) throws {
        let lexed = lex(source)
        let start = try #require(previousSwiftWhereClauseStart(in: lexed.tokens))

        for colonIndex in lexed.tokens.indices where colonIndex >= start && lexed.tokens[colonIndex].kind == .symbol(.colon) {
            let boundStart = colonIndex + 1
            let expected = previousSwiftWhereBoundEnd(in: lexed.tokens, from: boundStart)
            let actual = LeanParser.whereClauseBoundEnd(
                in: lexed.tokens, from: boundStart, diagnostics: lexed.diagnostics
            )
            #expect(actual == expected, Comment(rawValue: "\(source.debugDescription) at token \(boundStart)"))
        }

        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func nestedGenericConstraintsPreserveASTAndDiagnostics() throws {
        let source = """
        interface Marker
        class Box<T> where T : Comparable<Pair<T, String>>, T : Marker
        fun <T> identity(value: T): T where T : Comparable<Pair<T, String>>, T : Marker = value
        """
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let file = try #require(ast.files.first)
        let declarations = file.topLevelDecls.compactMap { ast.arena.decl($0) }
        let box = try #require(declarations.compactMap { declaration -> ClassDecl? in
            guard case let .classDecl(value) = declaration, context.interner.resolve(value.name) == "Box" else {
                return nil
            }
            return value
        }.first)
        let identity = try #require(declarations.compactMap { declaration -> FunDecl? in
            guard case let .funDecl(value) = declaration, context.interner.resolve(value.name) == "identity" else {
                return nil
            }
            return value
        }.first)

        #expect(context.diagnostics.diagnostics.map(\.code).isEmpty)
        #expect(box.typeParams.first?.upperBounds.count == 2)
        #expect(identity.typeParams.first?.upperBounds.count == 2)
        try expectNestedPairBound(box.typeParams[0].upperBounds[0], in: ast, interner: context.interner)
        try expectNestedPairBound(identity.typeParams[0].upperBounds[0], in: ast, interner: context.interner)
    }

    @Test
    func missingWhereBoundKeepsPreviousDiagnosticRange() throws {
        let source = "fun <T> identity(value: T) where T : , T : Marker = value"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let diagnostics = context.diagnostics.diagnostics
        let diagnostic = try #require(diagnostics.first)
        let colon = try #require(lex(source).tokens.first { $0.kind == .symbol(.colon) && $0.range.start.offset > 30 })

        #expect(diagnostics.map(\.code) == ["KSWIFTK-PARSE-0020"])
        #expect(diagnostic.primaryRange == colon.range)
        #expect(ast.files.first != nil)
    }

    @Test
    func assignmentBodyIsNotScannedAsAnotherConstraint() throws {
        let (ast, context) = try buildASTModule(
            from: "fun <T> identity(value: T) where T : Any = T : Marker",
            includeStdlib: false
        )
        let declarations = try #require(ast.files.first).topLevelDecls.compactMap { ast.arena.decl($0) }
        let identity = try #require(declarations.compactMap { declaration -> FunDecl? in
            guard case let .funDecl(value) = declaration, context.interner.resolve(value.name) == "identity" else {
                return nil
            }
            return value
        }.first)

        #expect(identity.typeParams.first?.upperBounds.count == 1)
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0020" })
    }

    private func expectNestedPairBound(_ bound: TypeRefID, in ast: ASTModule, interner: StringInterner) throws {
        guard case let .named(boundPath, boundArguments, nullable) = try #require(ast.arena.typeRef(bound)) else {
            Issue.record("Expected a named outer bound")
            return
        }
        #expect(boundPath.map(interner.resolve) == ["Comparable"])
        #expect(boundArguments.count == 1)
        #expect(!nullable)
        guard case let .invariant(pairID) = try #require(boundArguments.first),
              case let .named(pairPath, pairArguments, pairNullable) = try #require(ast.arena.typeRef(pairID)) else {
            Issue.record("Expected the nested Pair type argument")
            return
        }
        #expect(pairPath.map(interner.resolve) == ["Pair"])
        #expect(pairArguments.count == 2)
        #expect(!pairNullable)
    }

    private struct Depth {
        var angle = 0
        var paren = 0
        var bracket = 0
        var brace = 0
        var template = 0

        var isAtTopLevel: Bool {
            angle == 0 && paren == 0 && bracket == 0 && brace == 0
        }

        mutating func track(_ kind: TokenKind) {
            switch kind {
            case .symbol(.lessThan): angle += 1
            case .symbol(.greaterThan): angle = max(0, angle - 1)
            case .symbol(.lParen): paren += 1
            case .symbol(.rParen): paren = max(0, paren - 1)
            case .symbol(.lBracket): bracket += 1
            case .symbol(.rBracket): bracket = max(0, bracket - 1)
            case .symbol(.lBrace): brace += 1
            case .symbol(.rBrace): brace = max(0, brace - 1)
            case .templateExprStart: template += 1
            case .templateExprEnd: template = max(0, template - 1)
            default: break
            }
        }
    }

    private func previousSwiftWhereClauseStart(in tokens: [Token]) -> Int? {
        var depth = Depth()
        for (index, token) in tokens.enumerated() {
            depth.track(token.kind)
            if depth.isAtTopLevel, case .softKeyword(.where) = token.kind {
                return index
            }
        }
        return nil
    }

    private func previousSwiftWhereBoundEnd(in tokens: [Token], from start: Int) -> Int {
        var index = start
        var depth = Depth()
        while index < tokens.count {
            let token = tokens[index]
            if depth.isAtTopLevel,
               token.kind == .symbol(.comma) || token.kind == .symbol(.lBrace)
                || token.kind == .symbol(.semicolon) || token.kind == .symbol(.assign)
            {
                break
            }
            depth.track(token.kind)
            index += 1
        }
        return index
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("context(x: (T) -> U)", nil as Int?, true), ("context()", nil, true),
        ("value.context(x)", nil, false), ("value?.context(x)", nil, false),
        ("`context`(x)", nil, false), ("context(x", nil, false),
        ("context(x) + y", nil, false), ("(x)", nil, false),
        ("context(x)", 0, true), ("context(x)", 1, false), ("context(x)", 4, false),
    ])
    func contextClauseTailRequiresACompleteUnqualifiedClause(
        source: String, nodeIndex: Int?, expected: Bool
    ) throws {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children = lexed.tokens.dropLast().map { SyntaxChild.token(parser.arena.appendToken($0)) }
        if let nodeIndex {
            let range = try #require(lexed.tokens.last).range
            children.insert(.node(parser.arena.appendNode(kind: .statement, range: range, [])), at: nodeIndex)
        }
        #expect(LeanParser.consumedTokensEndWithContextClause(parser, children: children) == expected)
        #expect(parser.stream.index == 0)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [("name@", true), ("context@", true), ("`when`@", true), ("when@", false), ("name()", false), ("@", false)])
    func labelStartRequiresANameFollowedByAtSign(source: String, expected: Bool) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        #expect(parser.isLabelStart == expected)
        #expect(parser.stream.index == 0)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        "fun next()", "object Next {}", "class Next", "interface Next", "val next = 1",
        "var next = 1", "typealias Next = Int",
    ])
    func annotationArgumentRecoveryLeavesNextDeclaration(declaration: String) throws {
        let lexed = lex("@Tag(1\n" + declaration)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        parser.consumeLeadingPrefix(.annotations, into: &children, range: &range)
        let boundary = 4
        let missing = try #require(parser.arena.tokens.last)
        #expect(parser.stream.index == boundary)
        #expect(parser.stream.peek() == lexed.tokens[boundary])
        #expect(Array(parser.arena.tokens.dropLast()) == Array(lexed.tokens.prefix(boundary)))
        #expect(missing.kind == .missing(expected: .symbol(.rParen)))
        #expect(missing.range.start == lexed.tokens[boundary].range.start)
        #expect(missing.range.end == missing.range.start)
        #expect(children.count == boundary + 1)
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0001"])
        #expect(parser.diagnostics.diagnostics.first?.primaryRange == missing.range)
    }

    @Test(arguments: [
        "@Tag(\nfun () {})", "@Tag(\nobject : T {})", "@Tag(\nobject {})",
        "@Tag(x::\nclass Name)", "@Tag([\nfun nested()])", "@Tag(1",
    ])
    func annotationArgumentsKeepNestedContentAndLeaveEOF(source: String) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        parser.consumeLeadingPrefix(.annotations, into: &children, range: &range)
        #expect(parser.stream.atEOF())
        #expect(parser.arena.tokens == Array(lexed.tokens.dropLast()))
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func consumingAnnotationArgumentsHandlesNestingBeyondTheLookaheadBudget() {
        let depth = KotlinParser.declarationLookaheadWorkLimit
        let source = "@Tag(" + String(repeating: "[", count: depth) + "1"
            + String(repeating: "]", count: depth) + "\nfun next()"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()
        parser.consumeLeadingPrefix(.annotations, into: &children, range: &range)
        #expect(parser.stream.index == 4 + 2 * depth)
        #expect(parser.stream.peek().kind == .keyword(.fun))
        #expect(parser.arena.tokens.last?.kind == .missing(expected: .symbol(.rParen)))
        #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0001"])
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("@field: pkg.A<T>((1), [2]) tail", .complete(18)),
        ("@field: (", .incomplete(3)),
        ("@A(value", .incomplete(4)),
        ("@A(value\nfun later()", .incomplete(4)),
        ("@A([\nfun nested()]) tail", .complete(10)),
        ("@A(ref::\nclass Named) tail", .complete(8)),
    ] as [(String, LeanParser.AnnotationPrefixEnd)])
    func annotationPrefixEndsAtRecoveryOrFollowingToken(source: String, end: LeanParser.AnnotationPrefixEnd) {
        let lexed = lex("anchor " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()
        #expect(LeanParser.annotationPrefixEnd(parser, from: 0) == end)
        #expect(parser.stream.index == 1)
        #expect(parser.arena.tokens.isEmpty)
        #expect(parser.genuineDeclarationLookahead.isEmpty)
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func annotationPrefixBudgetReportsFirstUnchargedToken() {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        for count in [limit - 2, limit - 1] {
            let lexed = lex("@A(" + String(repeating: "1 ", count: count) + ") tail")
            let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
            let closing = 3 + count
            if count == limit - 2 {
                #expect(LeanParser.annotationPrefixEnd(parser, from: 0) == .complete(closing + 1))
                #expect(parser.diagnostics.diagnostics.isEmpty)
            } else {
                #expect(LeanParser.annotationPrefixEnd(parser, from: 0) == .overBudget(closing))
                #expect(parser.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007"])
                #expect(parser.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[closing].range)
            }
            #expect(parser.stream.index == 0)
        }
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("value class Id", true), ("enum class Color", true),
        ("companion object", true), ("companion()", false),
    ])
    func genuineDeclarationBridgeMatchesSwift(source: String, expected: Bool) {
        let lexed = lex(source)
        let swift = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        let lean = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())

        #expect(swift.startsGenuineDeclaration(at: 0) == expected)
        #expect((LeanParser.declarationPrefixVerdict(lean, at: 0) == .declaration) == expected)
        #expect(lean.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [
        ("@A get() = field", false), ("private set", false),
        ("get", true), ("@ get() = field", false),
    ])
    func propertyAccessorBridgeMatchesSwift(source: String, allowsBodyless: Bool) {
        let lexed = lex(source)
        let swift = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        let lean = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())

        let expected = swift.isPropertyAccessorStart(allowsBodyless: allowsBodyless)
        #expect(LeanParser.isPropertyAccessorStart(lean, allowsBodyless: allowsBodyless) == expected)
        #expect(lean.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["(T)", "(T\nprivate fun next() {}", "(T"])
    func balancedGroupBridgeMatchesSwiftRecoveryPosition(source: String) throws {
        let lexed = lex(source)
        let swift = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        let lean = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())

        _ = swift.parseBalancedGroup(opening: .lParen, closing: .rParen)
        let result = try #require(LeanParser.scanBalancedGroup(
            lean, opening: .lParen, closing: .rParen, allowsValueParameters: false, allowsWhenSubjectVariable: false
        ))
        #expect(result.consumed == swift.stream.index)
        #expect(result.unterminated == swift.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-PARSE-0004" })
        #expect(lean.diagnostics.diagnostics.isEmpty)
    }
}

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("", false, 0),
        ("", true, 0),
        ("} next val value", false, 1),
        ("}\n} next", false, 1),
        ("}", false, 1),
        ("} next", true, 0),
        ("val value", false, 0),
        (";", true, 0),
        ("junk\nnext", true, 1),
        ("junk\nnext", false, 2),
        ("junk ; next", true, 1),
        ("junk ; next", false, 3),
        ("junk } next", true, 1),
        ("junk } next", false, 3),
        ("junk catch e", true, 1),
        ("junk finally {}", true, 1),
        ("junk else next", true, 1),
        ("junk enum class Entry", false, 2),
        ("junk companion object Member", false, 2),
        ("junk\nprivate val value", false, 2),
        ("junk import path", false, 1),
    ])
    func recoveryStopsAtExpectedToken(source: String, inBlock: Bool, skipped: Int) {
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        var children: [SyntaxChild] = []
        var range = RangeAccumulator()

        parser.skipToSynchronizationPoint(inBlock: inBlock, into: &children, range: &range)

        #expect(parser.stream.index == skipped)
        #expect(parser.stream.peek() == lexed.tokens[skipped])
        #expect(children.count == skipped)
        if skipped == 0 {
            #expect(range.value == nil)
            #expect(lexed.diagnostics.diagnostics.isEmpty)
        } else {
            #expect(range.value == SourceRange(start: lexed.tokens[0].range.start, end: lexed.tokens[skipped - 1].range.end))
            #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0006"])
            #expect(lexed.diagnostics.diagnostics.map(\.message) == ["Skipped \(skipped) unexpected token(s)."])
        }
    }
}
