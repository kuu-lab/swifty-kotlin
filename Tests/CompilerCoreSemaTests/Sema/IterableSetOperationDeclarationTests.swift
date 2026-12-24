@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IterableSetOperationDeclarationTests {
    @Test
    func doesNotManufactureSetOperationsWithoutDeclarations() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Set<out T> : Collection<T>
            """,
            """
            fun check(list: List<Int>, set: Set<Int>) {
                list.union(set)
                set.intersect(list)
                set.subtract(list)
            }
            """,
        ], expecting: [.error(count: 3)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == Array(repeating: "KSWIFTK-SEMA-0024", count: 3))
    }

    @Test
    func resolvesExplicitSetOperationsWithoutStdlib() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.collections
            interface Set<out T> : Collection<T>
            fun <T> List<T>.union(other: Set<T>): Set<T> = other
            fun <T> Set<T>.intersect(other: List<T>): Set<T> = this
            fun <T> Set<T>.subtract(other: List<T>): Set<T> = this
            """,
            """
            fun check(list: List<Int>, set: Set<Int>) {
                list.union(other = set)
                set.intersect(other = list)
                set.subtract(other = list)
            }
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        for name in ["union", "intersect", "subtract"] {
            #expect(sema.bindings.callBindings.values.contains { binding in
                guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
                return symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name]
                    && binding.parameterMapping == [0: 0]
            })
        }
    }

    @Test
    func rejectsWrongLabelsAndNonIterableArgumentsThroughTheDeclaredOverloads() throws {
        let ctx = try semaContext(from: """
            fun check(list: List<Int>, set: Set<Int>) {
                list.union(elements = set)
                set.intersect(other = 7)
                set.subtract(elements = list)
            }
            """, expecting: [.error(count: 3)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.count == 3)
    }

    @Test
    func preservesWideningNamedArgumentsAndLexicalOverloads() throws {
        let ctx = try semaContext(from: """
            fun List<Int>.union(other: String): String = other
            fun check(list: List<Int>, set: Set<Number?>, optional: Set<Number?>?) {
                val joined: Set<Number?> = list.union(other = set)
                val common: Set<Number?> = list intersect set
                val remainder: Set<Number?>? = optional?.subtract(other = list)
                val lexical: String = list.union(other = "local")
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        for name in ["union", "intersect", "subtract"] {
            #expect(sema.bindings.callBindings.values.contains { binding in
                guard let symbol = sema.symbols.symbol(binding.chosenCallee) else { return false }
                return symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name]
                    && binding.parameterMapping == [0: 0]
            })
        }
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["union"]
        })
    }
}
