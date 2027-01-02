@testable import CompilerCore
import Foundation
import Testing

extension TemplateQuotedLiteralLeanTests {
    @Test
    func borrowedTemplateSlicesReturnByteOffsets() {
        let cases = [
            "\"é\\\"}\"",
            "'\\''",
            "\"\"\"}é\\\"\"\"",
            "\"final\\",
            "'",
            "\"\"\"unfinished",
        ]
        for literal in cases {
            let bytes = Data(("skip " + literal).utf8).dropFirst(4)
            #expect(LeanParser.skippedTemplateQuotedLiteralEnd(in: bytes, at: 1) == bytes.count)
            for start in [-1, 0, bytes.count, Int.max] {
                #expect(LeanParser.skippedTemplateQuotedLiteralEnd(in: bytes, at: start) == nil)
            }
        }
        #expect(LeanParser.skippedTemplateQuotedLiteralEnd(in: Data(), at: 0) == nil)
    }

    @Test
    func closingQuotesLeaveTheFollowingTemplateBrace() {
        for literal in ["\"{\\\"}\"", "'}'", "\"\"\"a\"}b\"\"\""] {
            let bytes = Data((literal + "}tail").utf8)
            #expect(LeanParser.skippedTemplateQuotedLiteralEnd(in: bytes, at: 0) == literal.utf8.count)
        }
    }
}
