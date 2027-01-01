@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension LocalFunctionHeaderTailLeanTests {
    @Test(arguments: [
        ("prefix : T where T : Any = x", true, 3, 7),
        ("prefix : T where T : Any = x", false, 7, 7),
        ("prefix where T : Any {}", true, 1, 5),
        ("prefix where T : Any {}", false, 1, 1),
        ("prefix : List<T> where T : Any;", true, 6, 10),
        ("prefix : T where T = x", true, 5, 5),
        ("prefix : List<T = x", true, 7, 7),
        ("prefix : = x", true, 2, 2),
    ])
    func typedLocalHeaderPositionsKeepWherePolicyAndNesting(
        source: String, allowsWhere: Bool, typeEnd: Int, body: Int
    ) throws {
        let input = lex(source)
        let result = try #require(LeanParser.localFunctionHeaderTail(
            in: Array(input.tokens.dropLast()), from: 1, allowsWhereClause: allowsWhere, diagnostics: input.diagnostics
        ))
        #expect(result.returnTypeEnd == typeEnd)
        #expect(result.bodyStart == body)
        #expect(input.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func localHeaderDistinguishesEndPositionFromInvalidStart() throws {
        let input = lex(": T")
        let end = input.tokens.endIndex
        let result = try #require(LeanParser.localFunctionHeaderTail(
            in: input.tokens, from: end, allowsWhereClause: true, diagnostics: input.diagnostics
        ))
        #expect(result.returnTypeEnd == end)
        #expect(result.bodyStart == end)
        #expect(input.diagnostics.diagnostics.isEmpty)
        for start in [-1, end + 1] {
            let diagnostics = DiagnosticEngine()
            #expect(LeanParser.localFunctionHeaderTail(
                in: input.tokens, from: start, allowsWhereClause: true, diagnostics: diagnostics
            ) == nil)
            #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-PARSE-0032"])
        }
    }
}
