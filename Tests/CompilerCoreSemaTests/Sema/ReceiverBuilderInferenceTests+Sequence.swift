@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension ReceiverBuilderInferenceTests {
    @Test(arguments: ["sequence", "iterator"])
    func userDefinedSequenceBuilderUsesReceiverConstraints(_ name: String) throws {
        let source = """
        class Builder<T> { fun use(block: () -> T) {} }
        fun <R> \(name)(builder: Builder<R>.() -> Unit): R = null as R
        fun main() {
            val result = \(name) { use { 1 } }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        #expect(sema.bindings.callBinding(for: call)?.substitutedTypeArguments == [sema.types.intType])
    }

    @Test(arguments: ["sequence", "iterator"])
    func userDefinedSequenceBuilderReportsUnknownMember(_ name: String) throws {
        let source = """
        class Builder<T> { fun use(block: () -> T) {} }
        fun <R> \(name)(builder: Builder<R>.() -> Unit): R = null as R
        fun main() {
            val result = \(name) { use { 1 }; missingMember() }
        }
        """
        let ctx = try semaContext(
            from: source, expecting: [.error(atLeast: true)],
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.message.contains("missingMember") })
    }
}
