#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ImplicitReceiverExplicitTypeArgumentsTests {
    @Test(arguments: [
        ("fun Receiver.one(block: (String) -> String): String = \"extension\"", false),
        ("fun <T, U> Receiver.one(block: (T) -> U): String = \"extension\"", false),
        ("fun <T> Receiver.one(block: (T) -> T): String = \"extension\"", true),
    ])
    func explicitAritySelectsTheOverloadBeforeTypingTheLambda(extensionSource: String, expectsReceiver: Bool) throws {
        let source = """
        class Receiver
        \(extensionSource)
        fun <T> one(block: (T) -> T): String = "topLevel"
        fun Receiver.probe(): String = one<Int> { it }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "one", in: ast, interner: ctx.interner))
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let signature = try #require(sema.symbols.functionSignature(for: callee))
        #expect((signature.receiverType != nil) == expectsReceiver)
        #expect(signature.typeParameterSymbols.count == 1)
    }
}
#endif
