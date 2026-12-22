@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapContainsValueOverloadResolutionTests {
    private static let declaration = """
    package kotlin.collections
    interface Map<K, out V> {
        fun containsValue(value: @UnsafeVariance V): Boolean
    }
    """

    @Test
    func doesNotIgnoreAnUndeclaredContainsValueLabel() throws {
        _ = try semaContext(from: [Self.declaration, """
        fun check(map: Map<Int, String>, word: String): Boolean = map.containsValue(wrong = word)
        """], expecting: [.error(atLeast: true)])
    }

    @Test
    func preservesNullableValuesAndConcreteOverrides() throws {
        let ctx = try semaContext(from: [Self.declaration, """
        class UserMap : Map<Int, String?> {
            override fun containsValue(value: String?): Boolean = value == null
        }
        fun callInterface(map: Map<Int, String?>): Boolean = map.containsValue(value = null)
        fun callConcrete(map: UserMap): Boolean = map.containsValue(value = null)
        """])
        let sema = try #require(ctx.sema)
        for components in [["kotlin", "collections", "Map", "containsValue"], ["UserMap", "containsValue"]] {
            let callee = try #require(sema.symbols.lookup(fqName: components.map(ctx.interner.intern)))
            #expect(sema.bindings.callBindings.values.contains {
                $0.chosenCallee == callee && $0.parameterMapping == [0: 0]
            })
        }
    }
}
