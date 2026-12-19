#if canImport(Testing)
import CompilerCore
import Foundation
import Testing

@Suite
struct CompilerSyntaxCompatibilityTests {
    @Test
    func qualifiedTokenTypesPreserveTheirCodableShape() throws {
        let expected = CompilerCore.Token(
            kind: .identifier(CompilerCore.InternedString(rawValue: 7)),
            range: CompilerCore.SourceRange(
                start: CompilerCore.SourceLocation(file: CompilerCore.FileID(rawValue: 2), offset: 3),
                end: CompilerCore.SourceLocation(file: CompilerCore.FileID(rawValue: 2), offset: 5)
            ),
            leadingTrivia: [.spaces(1)]
        )
        let existingToken = Data("""
        {"kind":{"identifier":{"_0":7}},"leadingTrivia":[{"spaces":{"_0":1}}],"range":{"end":{"file":2,"offset":5},"start":{"file":2,"offset":3}},"trailingTrivia":[]}
        """.utf8)

        #expect(try JSONDecoder().decode(CompilerCore.Token.self, from: existingToken) == expected)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(expected) == existingToken)
    }

    @Test
    func qualifiedIDStillDecodesLegacyKeyedValues() throws {
        let id = try JSONDecoder().decode(CompilerCore.NodeID.self, from: Data(#"{"rawValue":42}"#.utf8))
        #expect(id.rawValue == 42)
        #expect(try JSONEncoder().encode(id) == Data("42".utf8))
    }
}
#endif
