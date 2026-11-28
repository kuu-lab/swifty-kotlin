@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("Base<by>(by)", nil as Int?),
        ("Base<by>(by) by factory(by) by other", 7),
        ("I by first by second", 1),
        ("by first", 0),
    ])
    func supertypeScanFindsFirstTopLevelBy(entry: String, byOffset: Int?) throws {
        let lexed = lex("First, \(entry) {")
        let start = 2
        let result = try #require(
            LeanParser.scanSupertypeEntry(lexed.tokens, from: start, diagnostics: lexed.diagnostics)
        )
        #expect(result.byIndex == byOffset.map { start + $0 })
        #expect(lexed.tokens[result.end].kind == .symbol(.lBrace))
        #expect(!result.hasSeparator)
    }

    @Test
    func supertypeConstructorArgumentsNamedByStayInTheTypeEntry() throws {
        let (ast, context) = try buildASTModule(
            from: "class Box : Base(by), I by factory(by) { fun member() = 1 }",
            includeStdlib: false
        )
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        #expect(box.superTypeEntries.count == 2)
        let base = try #require(box.superTypeEntries.first)
        #expect(base.constructorArgs.count == 1)
        #expect(base.delegateExpression == nil)
        let delegated = try #require(box.superTypeEntries.dropFirst().first)
        #expect(delegated.delegateExpression != nil)
        #expect(box.memberFunctions.count == 1)
        assertExpectedDiagnostics([], in: context)
    }
}
