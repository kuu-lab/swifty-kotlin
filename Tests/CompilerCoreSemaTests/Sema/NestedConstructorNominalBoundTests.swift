@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedConstructorNominalBoundTests {
    private let declarations = """
    interface Sink<T>
    class Buffer<T> : Sink<T> {
        constructor(initialCapacity: Int)
        constructor()
    }
    class Feed<T>(val element: T)
    fun observe(value: Any?) {}
    fun <T, C : Sink<in T>> Feed<T>.store(destination: C): C = destination
    """

    @Test(arguments: ["Buffer()", "Buffer(initialCapacity = 2)", "Buffer<Int>()"])
    func receiverBoundContextSelectsGenericConstructor(_ constructor: String) throws {
        let ctx = try semaContext(from: """
        \(declarations)
        fun example(feed: Feed<Int>) {
            observe(feed.store(\(constructor)))
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let buffer = ctx.interner.intern("Buffer")
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee), name == buffer
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        #expect(sema.symbols.functionSignature(for: chosen)?.parameterTypes.count
                == (constructor.contains("initialCapacity") ? 1 : 0))
        let type = try #require(sema.bindings.exprType(for: call))
        guard case let .classType(instance) = sema.types.kind(of: type) else {
            Issue.record("Expected the actual generic constructor's nominal result.")
            return
        }
        #expect(instance.args == [.invariant(sema.types.intType)])
    }
}
