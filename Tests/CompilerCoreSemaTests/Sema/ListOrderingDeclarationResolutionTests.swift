@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListBinarySearchByDeclarationTests {
    @Test
    func preservesExplicitSearchDeclarationsWithoutStdlib() throws {
        let ctx = try semaContext(from: """
            fun <T> List<T>.binarySearchBy(key: T, selector: (T) -> T): Int = 0
            fun check(input: List<Int>): Int = input.binarySearchBy(selector = { it }, key = 2)
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["binarySearchBy"]
                && binding.parameterMapping == [0: 1, 1: 0]
        })
    }

    @Test
    func usesDeclaredLabelsAndChecksTheSelectorAndBoundsParameters() throws {
        let ctx = try semaContext(from: """
            fun check(input: List<Int>) {
                input.binarySearchBy(key = 2, transform = { value: Int -> value })
                input.binarySearchBy(2)
                input.binarySearchBy(2, fromIndex = "missing") { it }
            }
            """, expecting: [.error(count: 3)], includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(Set(ctx.errorDiagnostics.map(\.code)) == ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0480", "KSWIFTK-SEMA-0473"])
    }

    @Test
    func usesOrdinaryMappingForReorderedNamedArgumentsAndLocalOverloads() throws {
        let ctx = try semaContext(from: """
            fun List<Int>.binarySearchBy(tag: String): String = tag
            fun check(input: List<Int>, optional: List<Int>?, callback: (Int) -> Int) {
                val index: Int = input.binarySearchBy(selector = callback, toIndex = 4, key = 10, fromIndex = 1)
                val nullable: Int? = optional?.binarySearchBy(3) { it }
                val lexical: String = input.binarySearchBy(tag = "lexical")
            }
            """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "binarySearchBy"]
                && binding.parameterMapping == [0: 3, 1: 2, 2: 0, 3: 1]
        })
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["binarySearchBy"]
                && binding.parameterMapping == [0: 0]
        })
    }
}

@Suite
struct ListBinarySearchScopeResolutionTests {
    @Test
    func scopedExtensionWithNestedArgumentUsesOrdinaryBinding() throws {
        let ctx = try semaContext(from: [
            """
            package alternate
            fun List<Int>.binarySearch(label: String): String = label
            fun List<Int>.binarySearch(label: String, code: Int): String = label
            """,
            """
            package witness
            import alternate.binarySearch
            fun label(): String = "value"
            fun use(values: List<Int>): String = values.binarySearch(label = label())
            fun useReordered(values: List<Int>): String = values.binarySearch(code = 7, label = label())
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("binarySearch")
        let calls = ast.arena.exprs.enumerated().compactMap { index, expression -> (ExprID, Int)? in
            guard case let .memberCall(_, member, _, args, _) = expression,
                  member == name else { return nil }
            return (ExprID(rawValue: Int32(index)), args.count)
        }
        #expect(calls.count == 2)
        for argumentCount in [1, 2] {
            let call = try #require(calls.first { $0.1 == argumentCount }?.0)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(callee.fqName == ["alternate", "binarySearch"].map(ctx.interner.intern))
            #expect(binding.parameterMapping == (argumentCount == 1 ? [0: 0] : [0: 1, 1: 0]))
            #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
        }
    }
}

@Suite
struct ListComparatorSortedDeclarationTests {
    @Test
    func usesTheVisibleNamedOverloadsParameterAndResultTypes() throws {
        let ctx = try semaContext(from: """
        private fun List<Int>.sortedWith(order: String): String = order
        fun sorted(values: List<Int>): String = values.sortedWith(order = "lexical")
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let matches = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "sortedWith"
        }
        #expect(matches.count == 1)
        let binding = try #require(matches.first)
        #expect(binding.parameterMapping == [0: 0])
    }
}

@Suite
struct MutableListComparatorSortDeclarationTests {
    @Test
    func usesTheVisibleNamedOverloadsParameterAndResultTypes() throws {
        let ctx = try semaContext(from: """
        private fun MutableList<Int>.sortWith(order: String): String = order
        fun sorted(values: MutableList<Int>): String = values.sortWith(order = "lexical")
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let matches = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "sortWith"
        }
        #expect(matches.count == 1)
        let binding = try #require(matches.first)
        #expect(binding.parameterMapping == [0: 0])
    }
}

@Suite
struct MutableListNaturalSortDeclarationTests {
    @Test
    func usesTheVisibleNamedOverloadsParameterAndResultTypes() throws {
        let ctx = try semaContext(from: """
        private fun MutableList<Int>.sort(order: String): String = order
        fun sorted(values: MutableList<Int>): String = values.sort(order = "lexical")
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let matches = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "sort"
        }
        #expect(matches.count == 1)
        let binding = try #require(matches.first)
        #expect(binding.parameterMapping == [0: 0])
    }
}
