@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListElementAtOrElseDeclarationTests {
    @Test
    func doesNotInventAnElementAtOrElseDeclarationForList() throws {
        _ = try semaContext(from: """
        fun access(values: List<Int>): Int = values.elementAtOrElse(0) { it + 1 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func usesTheVisibleOverloadsParameterAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.elementAtOrElse(label: String, extra: Int): String = label
        fun access(values: List<Int>): String = values.elementAtOrElse(label = "local", extra = 0)
        """, includeStdlib: false)
    }

    @Test
    func mapsNamedDefaultAndIndexToTheirDeclaredParameters() throws {
        let ctx = try semaContext(from: """
        package kotlin.collections

        fun List<Int>.elementAtOrElse(index: Int, defaultValue: (Int) -> Int): Int =
            defaultValue(index)

        fun access(values: List<Int>): Int =
            values.elementAtOrElse(defaultValue = { it + 1 }, index = 2)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let bindings = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "elementAtOrElse"
        }
        #expect(bindings.count == 1)
        let binding = try #require(bindings.first)
        #expect(binding.parameterMapping == [0: 1, 1: 0])
    }
}

@Suite
struct ListGetOrElseDeclarationTests {
    @Test
    func doesNotInventAGetOrElseDeclarationForList() throws {
        _ = try semaContext(from: """
        fun access(values: List<Int>): Int = values.getOrElse(0) { it + 1 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func usesLexicalOverloadWithoutLegacyResultInference() throws {
        _ = try semaContext(from: """
        private fun List<Int>.getOrElse(label: String, extra: Int): String = label
        fun access(values: List<Int>): String = values.getOrElse(label = "local", extra = 0)
        """, includeStdlib: false)
    }

    @Test
    func mapsNamedDefaultAndIndexToTheDeclaredParameters() throws {
        let ctx = try semaContext(from: """
        package kotlin.collections

        fun List<Int>.getOrElse(index: Int, defaultValue: (Int) -> Int): Int = defaultValue(index)

        fun access(values: List<Int>): Int = values.getOrElse(defaultValue = { it + 1 }, index = 2)
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let bindings = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) } == "getOrElse"
        }
        #expect(bindings.count == 1)
        let binding = try #require(bindings.first)
        #expect(binding.parameterMapping == [0: 1, 1: 0])
    }

    @Test
    func rejectsAnUnknownCallbackLabelDespiteTheVisibleDeclaration() throws {
        _ = try semaContext(from: """
        package kotlin.collections

        fun List<Int>.getOrElse(index: Int, defaultValue: (Int) -> Int): Int = defaultValue(index)

        fun access(values: List<Int>): Int = values.getOrElse(index = 2, wrong = { it + 1 })
        """, expecting: [.error("KSWIFTK-SEMA-0002")], includeStdlib: false)
    }
}

@Suite
struct ListGetOrNullDeclarationTests {
    @Test
    func doesNotInventAGetOrNullDeclaration() throws {
        _ = try semaContext(from: """
        fun access(values: List<Int>): Int? = values.getOrNull(0)
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func usesTheVisibleOverloadsParameterAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.getOrNull(label: String): String = label
        fun access(values: List<Int>): String = values.getOrNull(label = "local")
        """, includeStdlib: false)
    }
}
