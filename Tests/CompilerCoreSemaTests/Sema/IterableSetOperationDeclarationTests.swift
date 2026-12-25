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

    @Test(arguments: [
        "fun invalid(xs: Set<String>) = xs.sum()",
        "fun invalid(xs: Set<Boolean>) = xs.sum()",
        "fun invalid(xs: Set<Int?>) = xs.sum()",
        "fun invalid(xs: Set<Int>) = xs.sum(1)",
        "fun invalid(xs: Set<Int>) = xs.average(1)",
    ])
    func setNumericAggregatesRejectInapplicableCalls(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func setNumericAggregatesPreserveDeclaredOverloads() throws {
        let ctx = try semaContext(from: """
            package probe
            fun Set<String>.sum(): String = "words"
            fun Set<Int>.sum(n: Int): String = "sum:" + n
            fun Set<Int>.average(n: Int): String = "avg:" + n
            fun wordSum(): String = setOf("x").sum()
            fun ownSum(): String = setOf(1).sum(3)
            fun ownAverage(): String = setOf(1).average(5)
            fun standardSum(): Int = setOf(1, 2).sum()
            fun standardAverage(): Double = setOf(1.0, 2.0).average()
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sum", "average"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.average", "kotlin.collections.sum",
            "probe.average", "probe.sum", "probe.sum",
        ])
    }
}
