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

@Suite
struct ListSliceOverloadResolutionTests {
    private static let rangeShape = "package kotlin.ranges; class IntRange"
    private static let sliceDeclarations = """
    package kotlin.collections

    fun <T> List<T>.slice(indices: IntRange): List<T> = this
    fun <T> List<T>.slice(indices: Iterable<Int>): List<T> = this
    """

    @Test
    func doesNotIgnoreAnUndeclaredSliceArgumentLabel() throws {
        let ctx = try semaContext(from: [Self.rangeShape, Self.sliceDeclarations, """
        fun invalid(list: List<Int>, indices: IntRange): List<Int> = list.slice(wrong = indices)
        """], expecting: [.error(atLeast: true)])
        let sema = try #require(ctx.sema)
        let slice = ["kotlin", "collections", "slice"].map(ctx.interner.intern)
        #expect(!sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == slice
        })
    }

    @Test
    func distinguishesDeclaredRangeAndIterableSliceParameters() throws {
        let ctx = try semaContext(from: [Self.rangeShape, Self.sliceDeclarations, """
        fun ranged(list: List<String>, indices: IntRange): List<String> = list.slice(indices = indices)
        fun many(list: List<String>, indices: Iterable<Int>): List<String> = list.slice(indices)
        """])
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "collections", "slice"].map(ctx.interner.intern)
        let chosen = sema.bindings.callBindings.values.map(\.chosenCallee).filter {
            sema.symbols.symbol($0)?.fqName == fqName
        }
        #expect(Set(chosen).count == 2)
        let names = chosen.compactMap { id -> String? in
            guard let parameter = sema.symbols.functionSignature(for: id)?.parameterTypes.first,
                  case let .classType(classType) = sema.types.kind(of: parameter),
                  let symbol = sema.symbols.symbol(classType.classSymbol)
            else { return nil }
            return ctx.interner.resolve(symbol.name)
        }
        #expect(Set(names) == ["IntRange", "Iterable"])
    }

    @Test(arguments: [
        "fun invalid(list: List<Int>, indices: Iterable<Int>): List<Int> = list.slice(indices)",
        "fun invalid(list: MutableList<Int>): List<Int> = list.slice(0..1)",
        "fun invalid(list: List<Int>?, indices: Iterable<Int>): List<Int>? = list?.slice(indices)",
    ])
    func undeclaredSliceReportsAnUnresolvedMember(source: String) throws {
        let ctx = try semaContext(from: [source], expecting: [.error(atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" })
    }

    @Test
    func lexicalListSliceStillResolvesWithoutStdlib() throws {
        let ctx = try semaContext(from: ["""
        fun List<Int>.slice(marker: String): String = marker
        fun selected(list: List<Int>): String = list.slice(marker = "local")
        """])
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("slice")
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName == [name]
        })
    }

}

@Suite
struct ListSubListDeclarationTests {
    @Test
    func doesNotInventSubListWithoutAnAvailableDeclaration() throws {
        _ = try semaContext(from: """
        fun readOnly(values: List<Int>): List<Int> = values.subList(0, 1)
        fun mutable(values: MutableList<Int>): MutableList<Int> = values.subList(0, 1)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 2)], includeStdlib: false)
    }

    @Test
    func usesVisibleExtensionWhenThereIsNoApplicableMember() throws {
        _ = try semaContext(from: """
        private fun List<Int>.subList(label: String): String = label
        fun select(values: List<Int>): String = values.subList(label = "lexical")
        """, includeStdlib: false)
    }
}

@Suite
struct ListDropLastWhileDeclarationTests {
    @Test
    func doesNotInventADropLastWhileDeclaration() throws {
        _ = try semaContext(from: """
        fun tail(values: List<Int>): List<Int> = values.dropLastWhile { it < 3 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func resolvesAVisibleOverloadWithItsOwnParameterAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.dropLastWhile(label: String): String = label
        fun tail(values: List<Int>): String = values.dropLastWhile(label = "local")
        """, includeStdlib: false)
    }
}

@Suite
struct ListTakeLastWhileDeclarationTests {
    @Test
    func doesNotInventATakeLastWhileDeclaration() throws {
        _ = try semaContext(from: """
        fun tail(values: List<Int>): List<Int> = values.takeLastWhile { it < 3 }
        """, expecting: [.error("KSWIFTK-SEMA-0024")], includeStdlib: false)
    }

    @Test
    func resolvesAVisibleOverloadWithItsOwnParameterAndResultTypes() throws {
        _ = try semaContext(from: """
        private fun List<Int>.takeLastWhile(label: String): String = label
        fun tail(values: List<Int>): String = values.takeLastWhile(label = "local")
        """, includeStdlib: false)
    }

    @Test
    func ordinaryPredicateOverloadDoesNotUseDeferredHOFMarker() throws {
        let context = try semaContext(from: """
        package sample
        private fun List<Int>.takeLastWhile(predicate: (Int) -> Boolean): String =
            if (predicate(1)) "yes" else "no"
        fun tail(values: List<Int>): String = values.takeLastWhile { it < 3 }
        fun safe(values: List<Int>?): String? = values?.takeLastWhile { it < 3 }
        """, includeStdlib: false)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return context.interner.resolve(name) == "takeLastWhile"
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        for call in calls {
            let args: [CallArgument]
            switch ast.arena.expr(call) {
            case let .memberCall(_, _, _, values, _), let .safeMemberCall(_, _, _, values, _):
                args = values
            default:
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: call))
            let selected = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(selected.fqName.map(context.interner.resolve) == ["sample", "takeLastWhile"])
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(args[0].expr))
        }
    }
}
