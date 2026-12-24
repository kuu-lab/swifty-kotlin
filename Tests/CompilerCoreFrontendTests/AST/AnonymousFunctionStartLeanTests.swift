import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct AnonymousFunctionStartLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }

    @Test
    func anonymousFunctionParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        val f = fun(x: Int): Int = x * 2
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func receiverAnonymousFunctionParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        val f = fun Int.(): Int = this + 1
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func namedFunctionDeclarationIsNotConsumedAsAnonymousFunction() throws {
        let (_, context) = try buildASTModule(from: """
        fun named(x: Int): Int = x
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func contextAnonymousFunctionParsesWithoutErrors() throws {
        let (_, context) = try buildASTModule(from: """
        @file:OptIn(kotlin.ExperimentalContextParameters::class)
        val f = context(x: String) fun(): String = x
        """, includeStdlib: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

extension AnonymousFunctionStartLeanTests {
    @Test(arguments: [
        ("context(cb: (Int) -> Int) suspend inline fun() = 1", 12 as Int?),
        ("context(x: String) fun(", 6),
        ("context() fun() = 1", 3),
        ("context fun() = 1", nil),
        ("context(cb: (Int) -> Int suspend fun() = 1", nil),
        ("context(x: String) suspend", nil),
        ("context(x: String); fun() = 1", nil),
        ("context(x: String) get fun() = 1", nil),
        ("context(x: String) fun (String).named() = 1", nil),
    ])
    func contextualPrefixReturnsRelativeAnonymousFunctionOffset(_ source: String, _ expected: Int?) {
        let lexed = lex("val f = " + source)
        let parser = BuildASTPhase.ExpressionParser(
            tokens: lexed.tokens.dropFirst(2).dropLast(),
            interner: lexed.interner,
            astArena: ASTArena(),
            diagnostics: lexed.diagnostics
        )
        parser.index += 1

        #expect(parser.contextParameterAnonymousFunctionOffset() == expected)
        #expect(!lexed.diagnostics.hasError)
    }
}
