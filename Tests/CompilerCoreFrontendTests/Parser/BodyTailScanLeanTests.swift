import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct InlineBodyScanLeanTests {

    @Test
    func ifElseParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true) println(1) else println(2)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func tryCatchFinallyParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            try println(1) catch (e: Exception) println(2) finally println(3)
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func whenEntryBodiesParseEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo(x: Int) {
            when (x) {
                1 -> println(1)
                else -> println(2)
            }
        }
        """, includeStdlib: false)
        _ = ast
    }

    @Test
    func multilineIfElseParsesEndToEnd() throws {
        let (ast, _) = try buildASTModule(from: """
        fun demo() {
            if (true)
                println(1)
            else
                println(2)
        }
        """, includeStdlib: false)
        _ = ast
    }
}

@Suite
struct TailScanLeanTests {

    @Test
    func testDeclaredTypeMayContinueOnNextLine() throws {
        let (_, ctx) = try buildASTModule(from: """
        fun value()
            : Int = 1
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }

    @Test
    func testDelegateObjectBraceRemainsInPropertyInitializer() throws {
        let (_, ctx) = try buildASTModule(from: """
        interface I
        class Impl : I
        val value: I by object : I {
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
    }

    @Test
    func testBodylessFunctionStopsBeforeCompanionObject() throws {
        let (ast, ctx) = try buildASTModule(from: """
        abstract class Host {
            abstract fun dropAll()
            companion object {
                fun reset() = 1
            }
        }
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "Got: \(ctx.errorDiagnostics)")
        let hasCompanion = ast.arena.decls.contains {
            guard case let .objectDecl(decl) = $0 else { return false }
            return decl.modifiers.contains(.companion)
        }
        #expect(hasCompanion)
    }
}

// The previous Swift tail loop is the parity reference. It shares the
// subparsers so the comparison isolates branch, stop, newline, and progress decisions.
// The focused corpus does not end with a when subject, so block parsing is shared directly.
