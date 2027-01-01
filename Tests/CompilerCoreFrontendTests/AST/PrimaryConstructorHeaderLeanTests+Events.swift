@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension PrimaryConstructorHeaderLeanTests {
    private func scanHeader(_ source: String) throws -> LeanParser.PrimaryConstructorHeaderScan {
        let input = lex(source)
        let result = try #require(LeanParser.scanPrimaryConstructorHeader(
            input.tokens, afterClassAt: 0, interner: input.interner, diagnostics: input.diagnostics
        ))
        #expect(input.diagnostics.diagnostics.isEmpty)
        return result
    }

    @Test
    func headerEventsKeepQualifiedNamesArgumentsAndModifierPositions() throws {
        let result = try scanHeader("class C @file:pkg.Mark<T>(1) private @More constructor()")
        #expect(result.stopIndex == 17)
        #expect(result.modifierIndices == [14])
        #expect(result.annotations == [
            .init(start: 2, name: 5 ..< 8, argumentsStart: 11, end: 14),
            .init(start: 15, name: 16 ..< 17, argumentsStart: 17, end: 17),
        ])
    }

    @Test
    func headerEventsDoNotConsumeUnknownTargetsOrMissingNames() throws {
        let invalid = try scanHeader("class C @unknown:Mark constructor()")
        #expect(invalid.stopIndex == 4)
        #expect(invalid.annotations == [.init(start: 2, name: 3 ..< 4, argumentsStart: 4, end: 4)])
        let missing = try scanHeader("class C @() constructor()")
        #expect(missing.stopIndex == 3)
        #expect(missing.annotations.isEmpty)
        let unclosed = try scanHeader("class C @Mark(")
        #expect(unclosed.annotations == [.init(start: 2, name: 3 ..< 4, argumentsStart: 4, end: 6)])
        #expect(unclosed.stopIndex == 6)
    }

    @Test
    func longConstructorHeaderKeepsAllModifierAndAnnotationOffsets() throws {
        let count = 1024
        let result = try scanHeader("class C " + String(repeating: "@A private ", count: count) + "constructor()")
        #expect(result.stopIndex == 2 + count * 3)
        #expect(result.modifierIndices == (0 ..< count).map { 4 + $0 * 3 })
        #expect(result.annotations.map(\.start) == (0 ..< count).map { 2 + $0 * 3 })
    }
}
