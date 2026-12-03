@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
