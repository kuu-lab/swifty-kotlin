@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ParserTypeArgumentBoundaryTests {}

extension ParserTypeArgumentBoundaryTests {
    @Test(arguments: [
        ("(T).name", nil as Int?, 4 as Int?), ("(T)?.name", nil, 4), ("(T)? .name", nil, 5),
        ("((T) -> U).name", nil, 8), ("(T).name", 3, 4), ("(T).name", 2, nil),
        ("(T).name", 0, nil), ("(T)", nil, nil), ("(T)?", nil, nil),
        ("(T", nil, nil), ("T.name", nil, nil), ("(T).", nil, 4),
    ])
    func parenthesizedReceiverStopsAfterSeparator(source: String, limit: Int?, expected: Int?) {
        let lexed = lex("anchor skip " + source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.stream.advance()

        let end = parser.offsetAfterParenthesizedReceiver(from: 1, maxDistance: limit)
        #expect(end == expected.map { $0 + 1 })
        #expect(parser.stream.index == 1)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

extension ParserTypeArgumentBoundaryTests {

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

extension ParserTypeArgumentBoundaryTests {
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

}

#if canImport(Testing)
extension ParserTypeArgumentBoundaryTests {
    @Test
    func deeplyNestedTypeArgumentConsumptionKeepsFollowingToken() {
        let nesting = 10_000
        let source = String(repeating: "< ", count: nesting) + "T " + String(repeating: "> ", count: nesting) + "tail"
        let lexed = lex(source)
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)

        let node = parser.parseTypeArguments()

        #expect(parser.arena.node(node).kind == .typeArgs)
        #expect(parser.stream.index == nesting * 2 + 1)
        #expect(parser.stream.peek() == lexed.tokens[lexed.tokens.count - 2])
        #expect(parser.diagnostics.diagnostics.isEmpty)
    }
}
#endif

extension ParserTypeArgumentBoundaryTests {
    @Test(arguments: ["context", "context(receiver: R)"])
    func unclosedTypeArgumentsPreserveModifierBeforeContext(context: String) {
        let lexed = lex("<T\nprivate \(context)\nfun next() {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        parser.modifierDeclarationLookahead[2] = false
        _ = parser.parseTypeArguments()

        #expect(parser.stream.index == 2)
        #expect(parser.stream.peek().kind == .keyword(.private))
        #expect(parser.modifierDeclarationLookahead == [2: false])
        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0005"])
        #expect(lexed.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[2].range)
    }

    @Test
    func bareContextWithoutOpeningParenthesisRemainsInTypeArguments() {
        let lexed = lex("<T\ncontext?>")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseTypeArguments()

        #expect(parser.stream.atEOF())
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: ["class", "private class"])
    func unclosedTypeArgumentsLeaveFollowingClassAtTheBoundary(declaration: String) {
        let lexed = lex("<T\n\(declaration) Next {}")
        let parser = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: lexed.diagnostics)
        _ = parser.parseTypeArguments()

        #expect(parser.stream.index == 2)
        #expect(lexed.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0005"])
        #expect(lexed.diagnostics.diagnostics.first?.primaryRange == lexed.tokens[2].range)
    }
}

#if canImport(Testing)
extension ParserTypeArgumentBoundaryTests {

    @Test
    func typeArgumentLookaheadBudgetAndCache() throws {
        let limit = KotlinParser.declarationLookaheadWorkLimit
        let lexed = lex("<T\n" + String(repeating: "private ", count: limit) + "T>")
        let modifierStart = 2
        let afterModifiers = modifierStart + limit
        try #require(lexed.tokens.indices.contains(afterModifiers))

        let uncached = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        _ = uncached.parseTypeArguments()
        #expect(uncached.stream.index == modifierStart)
        #expect(uncached.typeArgumentModifierLookahead.count == limit)
        #expect(uncached.typeArgumentModifierLookahead[afterModifiers - 1] == true)
        let budgetDiagnostic = uncached.diagnostics.diagnostics.first { $0.code == "KSWIFTK-PARSE-0007" }
        #expect(budgetDiagnostic?.primaryRange == lexed.tokens[afterModifiers].range)
        #expect(uncached.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0005"])

        let cached = KotlinParser(tokens: lexed.tokens, interner: lexed.interner, diagnostics: DiagnosticEngine())
        cached.typeArgumentModifierLookahead[afterModifiers] = false
        _ = cached.parseTypeArguments()
        #expect(cached.stream.atEOF())
        #expect(cached.typeArgumentModifierLookahead.count == limit + 1)
        #expect(cached.typeArgumentModifierLookahead[modifierStart] == false)
        #expect(cached.diagnostics.diagnostics.isEmpty)

        let annotation = lex("<T\n" + String(repeating: "@A ", count: limit + 1) + "T>")
        let annotated = KotlinParser(
            tokens: annotation.tokens, interner: annotation.interner, diagnostics: annotation.diagnostics
        )
        _ = annotated.parseTypeArguments()
        #expect(annotated.stream.index == modifierStart)
        #expect(annotation.diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0007", "KSWIFTK-PARSE-0005"])
        let excessiveAnnotation = try #require(annotation.tokens.dropFirst(modifierStart + limit * 2).first)
        #expect(annotation.diagnostics.diagnostics.first?.primaryRange == excessiveAnnotation.range)
    }
}
#endif
