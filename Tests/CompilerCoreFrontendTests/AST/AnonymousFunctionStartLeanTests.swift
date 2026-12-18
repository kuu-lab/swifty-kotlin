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
