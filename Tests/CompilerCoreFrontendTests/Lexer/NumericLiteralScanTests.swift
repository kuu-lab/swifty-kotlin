@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NumericLiteralScanTests {
    struct Example: Sendable {
        let literal: String
        let expectation: @Sendable (String) -> TokenKind
        let problems: [(code: String, message: String, Range<Int>)]

        init(
            _ literal: String, _ expectation: @escaping @Sendable (String) -> TokenKind,
            _ problems: [(String, String, Range<Int>)] = []
        ) {
            self.literal = literal
            self.expectation = expectation
            self.problems = problems
        }
    }

    static let invalidNumber = "Invalid number format in numeric literal."

    @Test(arguments: [
        Example("42", { .intLiteral($0) }),
        Example("42L", { .longLiteral($0) }),
        Example("42l", { .longLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Use uppercase 'L' for Long suffix; lowercase 'l' is not allowed.", 2 ..< 3),
        ]),
        Example("42u", { .uintLiteral($0) }),
        Example("42U", { .uintLiteral($0) }),
        Example("42UL", { .ulongLiteral($0) }),
        Example("42uL", { .ulongLiteral($0) }),
        Example("42ul", { .ulongLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Use uppercase 'L' for ULong suffix; lowercase 'l' is not allowed.", 3 ..< 4),
        ]),
        Example("4.5", { .doubleLiteral($0) }),
        Example("4.5f", { .floatLiteral($0) }),
        Example("4.5F", { .floatLiteral($0) }),
        Example("1e5", { .doubleLiteral($0) }),
        Example("1e+5", { .doubleLiteral($0) }),
        Example("1e-5", { .doubleLiteral($0) }),
        Example("1E5", { .doubleLiteral($0) }),
        Example("0x1F", { .intLiteral($0) }),
        Example("0X1f", { .intLiteral($0) }),
        Example("0x1FL", { .longLiteral($0) }),
        Example("0b101", { .intLiteral($0) }),
        Example("0B101u", { .uintLiteral($0) }),
        Example("1_000_000", { .intLiteral($0) }),
        Example("0x1F_F", { .intLiteral($0) }),
        Example("007", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0005", "Leading zeros are not allowed in integer literals.", 0 ..< 3),
        ]),
        Example("0", { .intLiteral($0) }),
        Example("0o17", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Octal literal prefix '0o' is not supported in Kotlin.", 0 ..< 2),
        ]),
        Example("0O17", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Octal literal prefix '0o' is not supported in Kotlin.", 0 ..< 2),
        ]),
        Example("1_", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0006", "Trailing underscore in numeric literal.", 1 ..< 2),
        ]),
        Example("0x_1F", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0006", "Invalid underscore placement in numeric literal.", 2 ..< 3),
        ]),
        Example("0x1F_", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0006", "Trailing underscore in numeric literal.", 4 ..< 5),
        ]),
        Example("2.5u", { .uintLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Unsigned suffix 'u'/'U' is not allowed on floating-point literals.", 3 ..< 4),
        ]),
        Example("2.5L", { .longLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Long suffix 'L' is not allowed on floating-point literals.", 3 ..< 4),
        ]),
        Example("0b101f", { .floatLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Float suffix is not allowed on hex or binary literals.", 5 ..< 6),
        ]),
        Example("5d", { .doubleLiteral($0) }, [
            ("KSWIFTK-LEX-0003", "Double suffix 'd'/'D' is not supported in Kotlin.", 1 ..< 2),
        ]),
        Example("1e", { .doubleLiteral($0) }, [
            ("KSWIFTK-LEX-0003", invalidNumber, 0 ..< 3),
        ]),
        Example("0x", { .intLiteral($0) }, [
            ("KSWIFTK-LEX-0003", invalidNumber, 0 ..< 3),
        ]),
    ])
    func scansLiteralWithExactDiagnostics(_ example: Example) {
        let source = example.literal + " +"
        let result = lex(source)
        let literalEnd = example.literal.utf8.count
        let end = source.utf8.count
        let tokens = [
            Token(kind: example.expectation(example.literal), range: range(0 ..< literalEnd), leadingTrivia: []),
            Token(kind: .symbol(.plus), range: range((end - 1) ..< end), leadingTrivia: [.spaces(1)]),
            Token(kind: .eof, range: range(end ..< end), leadingTrivia: []),
        ]

        #expect(result.tokens == tokens)
        #expect(result.diagnostics.diagnostics == example.problems.map { code, message, offsets in
            Diagnostic(severity: .error, code: code, message: message, primaryRange: range(offsets), secondaryRanges: [])
        })
    }

    @Test
    func dotNotFollowedByDigitStopsLiteral() {
        let result = lex("4.x")
        let tokens = result.tokens
        #expect(tokens.count == 4)
        guard case let .intLiteral(text) = tokens[0].kind else {
            Issue.record("expected int literal, got \(tokens[0].kind)")
            return
        }
        #expect(text == "4")
        #expect(tokens[0].range == range(0 ..< 1))
    }

    @Test
    func leanBridgeScansLongLiteralFromByteOffset() throws {
        let digits = String(repeating: "9", count: 4096)
        let source = "1 " + digits + "L +"
        let start = 2
        let scan = try #require(LeanParser.scanNumericLiteral(Data(source.utf8), start: start, cursor: start))

        #expect(scan.endPos == start + digits.utf8.count + 1)
        #expect(scan.kind == 1)
        #expect(scan.diags.isEmpty)
    }

    @Test
    func leanBridgeReportsDiagnosticsInOrder() throws {
        let scan = try #require(LeanParser.scanNumericLiteral(Data("42ul".utf8), start: 0, cursor: 0))

        #expect(scan.endPos == 4)
        #expect(scan.kind == 2)
        #expect(scan.diags.count == 1)
        #expect(scan.diags.first?.variant == 3)
    }

    private func range(_ offsets: Range<Int>) -> SourceRange {
        let file = FileID(rawValue: 0)
        return SourceRange(
            start: SourceLocation(file: file, offset: offsets.lowerBound),
            end: SourceLocation(file: file, offset: offsets.upperBound)
        )
    }
}
