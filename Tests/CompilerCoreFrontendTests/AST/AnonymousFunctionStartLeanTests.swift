@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct AnonymousFunctionStartLeanTests {
    private func bit(_ bit: UInt64) -> UInt64 { UInt64(1) << bit }
    private var funKeyword: UInt64 { bit(0) }
    private var lparen: UInt64 { bit(1) }
    private var rparen: UInt64 { bit(2) }
    private var lessThan: UInt64 { bit(5) }
    private var greaterThan: UInt64 { bit(6) }
    private var dot: UInt64 { bit(7) }
    private var identifier: UInt64 { bit(13) }

    private func scan(_ words: [UInt64]) -> Bool? {
        LeanParser.anonymousFunctionStart([UInt64(words.count)] + words)
    }

    @Test
    func bridgeAcceptsAnonymousFunctionForms() throws {
        #expect(try #require(scan([funKeyword, lparen])))
        #expect(try #require(scan([funKeyword, lessThan, identifier, greaterThan, lparen])))
        #expect(try #require(scan([funKeyword, dot, lparen])))
    }

    @Test
    func bridgeRejectsNamedFunctionDeclaration() throws {
        #expect(try #require(scan([funKeyword, identifier, lparen])) == false)
        #expect(try #require(scan([identifier, lparen])) == false)
    }

    @Test
    func bridgeDistinguishesNamedParenthesizedReceiver() throws {
        #expect(try #require(scan([funKeyword, lparen, identifier, rparen, dot, lparen])))
        #expect(try #require(scan([funKeyword, lparen, identifier, rparen, dot, identifier, lparen])) == false)
    }

    @Test
    func bridgePreservesSignedDepthForUnmatchedClosers() throws {
        #expect(try #require(scan([funKeyword, rparen, greaterThan, lparen])) == false)
    }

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
