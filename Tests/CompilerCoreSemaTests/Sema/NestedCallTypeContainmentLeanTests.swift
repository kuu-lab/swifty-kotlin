@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedCallTypeContainmentLeanTests {

    @Test
    func nestedFactoryBindsTheTypeInferredFromTheEarlierArgument() throws {
        let context = try semaContext(from: """
        class Box<T>(val value: T)
        fun <T> makeBox(): Box<T> = Box("factory" as T)
        fun <T> consume(first: Box<T>, second: Box<T>): T = second.value
        fun inferred() {
            val result = consume(Box("first"), makeBox())
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let factory = try #require(nameRefCallExprID(named: "makeBox", in: ast, interner: context.interner))
        let outer = try #require(nameRefCallExprID(named: "consume", in: ast, interner: context.interner))
        #expect(sema.bindings.callBinding(for: factory)?.substitutedTypeArguments == [sema.types.stringType])
        #expect(sema.bindings.exprType(for: outer) == sema.types.stringType)
    }
}
