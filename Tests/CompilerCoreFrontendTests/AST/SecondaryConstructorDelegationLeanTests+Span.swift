@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension SecondaryConstructorDelegationLeanTests {
    @Test(arguments: ["()", "() :", "() : wrong()", "(nested() : this()", "unrelated", ""])
    func absentDelegationDoesNotReportTransportFailure(source: String) {
        let input = lex(source)
        let result = LeanParser.scanSecondaryConstructorDelegation(
            input.tokens, parameterOpen: 0, diagnostics: input.diagnostics
        )
        #expect(result == nil)
        #expect(input.diagnostics.diagnostics.isEmpty)
    }

    @Test
    func delegationSpansDistinguishMissingEmptyAndUnclosedArguments() throws {
        let cases: [(String, Int, ConstructorDelegationKind, Int, Range<Int>?)] = [
            ("constructor() : super", 1, .super_, 4, nil),
            ("() this()", 0, .this, 2, 4 ..< 5),
            ("() : this(", 0, .this, 3, 5 ..< 5),
            ("() : super(foo(1)", 0, .super_, 3, 5 ..< 9),
            ("(f()) : this(a, g()) {}", 0, .this, 6, 8 ..< 14),
        ]
        for (source, open, kind, index, arguments) in cases {
            let input = lex(source)
            let result = try #require(LeanParser.scanSecondaryConstructorDelegation(
                Array(input.tokens.dropLast()), parameterOpen: open, diagnostics: input.diagnostics
            ), "\(source)")
            #expect(result.kind == kind)
            #expect(result.keywordIndex == index)
            #expect(result.arguments == arguments)
            #expect(input.diagnostics.diagnostics.isEmpty)
        }
        let unterminated = lex("() : super(foo(1)")
        let result = try #require(LeanParser.scanSecondaryConstructorDelegation(
            unterminated.tokens, parameterOpen: 0, diagnostics: unterminated.diagnostics
        ))
        #expect(result.arguments == 5 ..< unterminated.tokens.count)
        #expect(unterminated.diagnostics.diagnostics.isEmpty)
    }
}
