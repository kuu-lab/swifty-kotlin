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

    @Test
    func doesNotInventContainsValueWithoutADeclaration() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Map<K, out V>
            """,
            """
            fun check(input: Map<Int, String?>) { input.containsValue(value = null) }
            """,
        ], expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

    @Test
    func preservesTheDeclaredValueTypeOnProjectedAndNullableReceivers() throws {
        let ctx = try semaContext(from: [Self.declaration, """
        fun checked(input: Map<Int, out Number?>, optional: Map<Int, Number?>?) {
            val present: Boolean = input.containsValue(value = 7)
            val absent: Boolean? = optional?.containsValue(value = null)
        }
        """])
        let sema = try #require(ctx.sema)
        let member = try #require(sema.symbols.lookup(
            fqName: ["kotlin", "collections", "Map", "containsValue"].map(ctx.interner.intern)
        ))
        #expect(sema.bindings.callBindings.values.count {
            $0.chosenCallee == member && $0.parameterMapping == [0: 0]
        } == 2)
    }
}
