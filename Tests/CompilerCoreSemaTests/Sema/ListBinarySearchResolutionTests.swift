@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListBinarySearchByDeclarationTests {
    @Test
    func doesNotManufactureASelectorSearchWithoutADeclaration() throws {
        let ctx = try semaContext(from: """
            fun check(input: List<Int>): Int = input.binarySearchBy(2) { it }
            """, expecting: [.error(count: 1)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0024"])
    }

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
            """,
            """
            package witness
            import alternate.binarySearch
            fun label(): String = "value"
            fun use(values: List<Int>): String = values.binarySearch(label = label())
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("binarySearch")
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, member, _, args, _) = expression,
                  member == name, args.count == 1 else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["alternate", "binarySearch"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }
}
