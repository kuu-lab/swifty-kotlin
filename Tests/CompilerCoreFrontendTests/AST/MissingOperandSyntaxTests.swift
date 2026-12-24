#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct MissingBinaryOperandParsingTests {
    @Test
    func rejectsMissingRightOperandBeforeClosingBrace() throws {
        let (_, context) = try buildASTModule(
            from: "fun main() { val x = 1 + }",
            includeStdlib: false
        )

        let diagnostic = try #require(context.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0001"
        })
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "Expected expression.")
    }

    @Test(arguments: [
        "1 +",
        "1 -",
        "1 *",
        "1 /",
        "1 %",
        "1 ..",
        "1 ..<",
        "1 step",
        "1 downTo",
        "1 downTo 0 step",
        "1 == ",
        "1 === ",
        "a &&",
        "a ||",
        "a ?:",
        "1 <",
        "1 <=",
        "1 >",
        "1 >=",
        "1 !=",
        "1 !==",
    ])
    func rejectsBinaryOperatorWithoutRightOperand(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        _ = parser.parse()

        let diagnostic = try #require(lexed.diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0001"
        })
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message == "Expected expression.")
    }

    @Test(arguments: [
        "1 + 2",
        "1 - 2",
        "1 * 2 / 3 % 4",
        "1 .. 5",
        "1 ..< 5",
        "1..5 step 2",
        "10 downTo 0",
        "10 downTo 0 step 3",
        "a ?: 0",
        "a ?: 0 ?: 5",
        "a && b",
        "a || b && c",
        "1 == 2",
        "1 === 2",
        "1 != 2",
        "1 !== 2",
        "1 < 2",
        "1 <= 2",
        "1 > 2",
        "1 >= 2",
        "1 + 2 * 3 - 4",
        "-a + +b",
    ])
    func acceptsCompleteBinaryExpressions(_ source: String) throws {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )

        #expect(parser.parse() != nil)
        #expect(lexed.diagnostics.diagnostics.isEmpty)
    }
}

@Suite
struct MissingInfixOperandParsingTests {
    private func parse(_ source: String) -> DiagnosticEngine {
        let lexed = lex(source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        _ = parser.parse()
        return lexed.diagnostics
    }

    @Test(arguments: [
        "1 as",
        "1 as )",
        "1 as? )",
        "x as + y",
    ])
    func rejectsMissingAsCastType(_ source: String) throws {
        let diagnostics = parse(source)
        let diagnostic = try #require(diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0005" && $0.message == "Expected type after 'as'."
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "1 is",
        "1 is )",
        "1 !is )",
    ])
    func rejectsMissingIsCheckType(_ source: String) throws {
        let diagnostics = parse(source)
        let diagnostic = try #require(diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0005" && $0.message == "Expected type after 'is'."
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "1 in",
        "1 !in )",
        "x in ,",
    ])
    func rejectsMissingInOperand(_ source: String) throws {
        let diagnostics = parse(source)
        let diagnostic = try #require(diagnostics.diagnostics.first {
            $0.code == "KSWIFTK-PARSE-0001" && $0.message == "Expected expression after 'in'."
        })
        #expect(diagnostic.severity == .error)
    }

    @Test(arguments: [
        "1 as Int",
        "1 as? Int",
        "1 is Int",
        "x !is String",
        "x in 1..5",
        "x !in list",
    ])
    func acceptsCompleteInfixOperands(_ source: String) {
        let diagnostics = parse(source)
        #expect(diagnostics.diagnostics.isEmpty)
    }
}
#endif
