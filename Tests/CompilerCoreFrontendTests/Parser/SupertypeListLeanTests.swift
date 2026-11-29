@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        "Pair<A, B>, I by run(first, second), J",
        "Pair<A, B>, I by object : I, J {}, J",
        "Pair<A, B>, I by if (ready(first, second)) { left } else { right }, J",
    ])
    func supertypeListPreservesEntriesAndClassBody(header: String) throws {
        let (ast, context) = try buildASTModule(from: "class Box : \(header) { fun member() = 1 }",
                                               includeStdlib: false)
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        #expect(box.superTypeEntries.count == 3)
        let delegated = try #require(box.superTypeEntries.dropFirst().first)
        #expect(delegated.delegateExpression != nil)
        #expect(box.memberFunctions.count == 1)
        assertExpectedDiagnostics([], in: context)
    }

    @Test(arguments: ["I by run(a, b) {", "I by run(a, b)", "I<A, B"])
    func supertypeScanLeavesDeclarationBraceAndEOF(source: String) throws {
        let lexed = lex(source)
        let stop = try #require(LeanParser.scanSupertypeEntry(lexed.tokens, from: 0, diagnostics: lexed.diagnostics))
        let expected = try #require(lexed.tokens.firstIndex {
            $0.kind == .symbol(.lBrace) || $0.kind == .eof
        })
        #expect(stop.end == expected)
        #expect(!stop.hasSeparator)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }

    @Test(arguments: [("class Box :", ":"), ("class Box : {}", "{")])
    func missingSupertypeDiagnosticPointsToTheBoundary(source: String, boundary: Character) throws {
        let (_, context) = try buildASTModule(from: source, includeStdlib: false)
        assertExpectedDiagnostics([.error("KSWIFTK-PARSE-0020", containing: "Expected type after ':'.")], in: context)
        let diagnostic = try #require(context.diagnosticsWithCode("KSWIFTK-PARSE-0020").first)
        let position = try #require(source.firstIndex(of: boundary))
        let offset = source[..<position].utf8.count
        #expect(diagnostic.primaryRange?.start.offset == offset)
        #expect(diagnostic.primaryRange?.end.offset == offset + 1)
    }
}
