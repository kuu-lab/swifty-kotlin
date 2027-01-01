@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension AnnotationHeadLeanTests {
    @Test(arguments: [false, true])
    func qualifiedHeadAtNonzeroOffsetPreservesTargetDisposition(allow: Bool) throws {
        let input = lex("prefix @get:outer.Inner<T>()")
        let result = try #require(LeanParser.scanAnnotationHead(
            input.tokens, at: 1, interner: input.interner, allowUseSiteTarget: allow
        ))
        #expect(result.name == 4 ..< 7)
        #expect(result.useSiteTargetIndex == (allow ? 2 : nil))
        #expect(result.invalidUseSiteTargetIndex == (allow ? nil : 2))
    }

    @Test(arguments: ["@ordinary:Mark", "@get", "@get.", "@get.Tag"])
    func identifierWithoutRecognizedTargetStaysInName(source: String) throws {
        let input = lex(source)
        let result = try #require(LeanParser.scanAnnotationHead(
            input.tokens, at: 0, interner: input.interner, allowUseSiteTarget: true
        ))
        #expect(result.name == (source == "@get.Tag" ? 1 ..< 4 : 1 ..< 2))
        #expect(result.useSiteTargetIndex == nil)
        #expect(result.invalidUseSiteTargetIndex == nil)
    }

    @Test(arguments: ["", "@", "@get:", "@receiver:.", "function", "@(ignored)"])
    func unrecognizedAnnotationHeadDoesNotEmitAResult(source: String) {
        let input = lex(source)
        for allow in [false, true] {
            #expect(LeanParser.scanAnnotationHead(
                input.tokens, at: 0, interner: input.interner, allowUseSiteTarget: allow
            ) == nil)
        }
    }
}
