@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeArgumentsLeanParityTests {
    @Test(arguments: [
        ("value", false, false, 0),
        ("name = value", true, false, 2),
        ("*value", false, true, 1),
        ("name = *value", true, true, 3),
        ("`when` = *value", true, true, 3),
        ("private = value", true, false, 2),
        ("get = *value", true, true, 3),
        ("when = value", false, false, 0),
        ("name == value", false, false, 0),
        ("*name = value", false, true, 1),
        ("name = *", true, true, 3),
        ("", false, false, 0),
    ])
    func callArgumentPrefixKeepsTheLabelAndExpressionOffsets(
        source: String, named: Bool, spread: Bool, expressionOffset: Int
    ) throws {
        let lexed = lex("prefix \(source)")
        let argument = lexed.tokens.dropFirst().dropLast()
        let scanned = try #require(LeanParser.scanCallArgumentPrefix(argument, diagnostics: lexed.diagnostics))
        #expect(scanned.labelIndex == (named ? argument.startIndex : nil))
        #expect(scanned.isSpread == spread)
        #expect(scanned.expressionStart == argument.startIndex + expressionOffset)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}
