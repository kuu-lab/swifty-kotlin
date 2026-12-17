#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct NestedCallExpectedTypeLeanMigrationTests {
    @Test
    func overloadRefinesNestedSelectorToTheExpectedElementType() throws {
        let context = try semaContext(from: """
        class KeySelector<T>(val select: (T) -> Int)
        fun <T> selectorBy(key: (T) -> Int): KeySelector<T> = KeySelector(key)
        fun pick(value: Int, key: KeySelector<in Int>): Int = value
        fun pick(value: Int): Int = 0
        fun pick(value: Int, limit: String): Int = 1
        fun main(): Int = pick(3, selectorBy { -it })
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let selector = try #require(nameRefCallExprID(named: "selectorBy", in: ast, interner: context.interner))
        let pick = try #require(nameRefCallExprID(named: "pick", in: ast, interner: context.interner))
        let chosen = try #require(sema.bindings.callBinding(for: pick)?.chosenCallee)
        let parameters = try #require(sema.symbols.functionSignature(for: chosen)?.parameterTypes)
        let result = try #require(sema.bindings.exprType(for: selector))
        #expect(sema.bindings.callBinding(for: selector)?.substitutedTypeArguments == [sema.types.intType])
        #expect(parameters.count == 2)
        let key = try #require(parameters.last)
        #expect(sema.types.isSubtype(result, key))
    }

}
#endif
