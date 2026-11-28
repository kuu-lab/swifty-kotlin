@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test
    func delegateRejectsSemicolonBeforeParenthesizedCallSuffix() throws {
        let source = "class Box(d: I) : I by (d;).next()"
        let (ast, context) = try buildASTModule(from: source, includeStdlib: false)
        let box = try #require(firstClassDecl(named: "Box", in: ast, interner: context.interner))
        let entry = try #require(box.superTypeEntries.first)
        #expect(entry.delegateExpression == nil)
        assertExpectedDiagnostics([.error("KSWIFTK-PARSE-0018", containing: "Unexpected token after expression.")],
                                  in: context)
        let diagnostic = try #require(context.diagnosticsWithCode("KSWIFTK-PARSE-0018").first)
        let semicolon = try #require(source.firstIndex(of: ";"))
        #expect(diagnostic.primaryRange?.start.offset == source[..<semicolon].utf8.count)
    }
}
