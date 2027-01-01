@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension LocalDeclarationTailLeanTests {
    @Test(arguments: [
        ("val x", nil, nil, nil, false),
        ("var x = item", nil, nil, 4, false),
        ("val x by lazyValue", nil, nil, 4, true),
        ("val x: T", 4 ..< 5, 3, nil, false),
        ("var x: List<T> = item", 4 ..< 8, 8, 9, false),
        ("val x: T by lazyValue", 4 ..< 5, 5, 6, true),
        ("val x: = item", 4 ..< 4, 4, 5, false),
        ("val x:", 4 ..< 4, 3, nil, false),
        ("val x: T;", 4 ..< 5, 5, nil, false),
    ] as [(String, Range<Int>?, Int?, Int?, Bool)])
    func declarationTailRebasesNonzeroSlicesOnce(
        declaration: String, annotation: Range<Int>?, diagnostic: Int?, initializer: Int?, delegated: Bool
    ) throws {
        let input = lex("prefix " + declaration)
        let slice = input.tokens.dropFirst().dropLast()
        let result = try #require(LeanParser.localDeclarationTail(slice, diagnostics: input.diagnostics))
        #expect(result.annotation?.tokens == annotation)
        #expect(result.annotation?.diagnosticIndex == diagnostic)
        #expect(result.initializerStart == initializer)
        #expect(result.isDelegated == delegated)
        #expect(input.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func emptyDeclarationTailHasNoAnnotationOrInitializer() throws {
        let input = lex("prefix")
        let empty = input.tokens.dropFirst(input.tokens.count)
        let result = try #require(LeanParser.localDeclarationTail(empty, diagnostics: input.diagnostics))
        #expect(result.annotation == nil)
        #expect(result.initializerStart == nil)
        #expect(!result.isDelegated)
        #expect(input.diagnostics.diagnostics.isEmpty)
    }
}
