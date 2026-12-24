@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionIndexedHOFResolutionTests {
    @Test func derivesIndexAndNestedElementTypesFromSourceDeclarations() throws {
        let ctx = try semaContext(from: """
        fun probe(items: Iterable<List<String?>>, list: List<String?>) {
            val mapped: List<String?> = items.mapIndexed { index, values -> values[index] }
            val mappedNonNull: List<Int> = list.mapIndexedNotNull { index, value -> value?.length?.plus(index) }
            val filtered: List<List<String?>> = items.filterIndexed { index, values -> values.size > index }
            items.forEachIndexed { index, values -> println(values[index]) }
        }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names: Set<String> = ["mapIndexed", "mapIndexedNotNull", "filterIndexed", "forEachIndexed"]
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, callee, _, _, _) = expression else { return false }
            return names.contains(ctx.interner.resolve(callee))
        }
        #expect(calls.count == names.count)
        for id in calls {
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        }
    }

    @Test func rejectsIndexedPredicateReturningInt() throws {
        _ = try semaContext(from: """
        fun probe(items: List<Int>) = items.filterIndexed { index, value -> index + value }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: [
        "fun invalid(xs: List<Int>, f: (Int,Int)->String) = xs.zipWithNext<String,String>(f)",
        "fun invalid(xs: Sequence<Int>, f: (Int,Int)->String) = xs.zipWithNext<Int,Int>(f)",
    ])
    func rejectsInapplicableExplicitZipTransformTypes(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func explicitZipTransformFunctionValuesBindSourceDeclarations() throws {
        let ctx = try semaContext(from: """
            fun eager(xs: List<Int>, f: (Int,Int)->String): List<String> =
                xs.zipWithNext<Int,String>(f)
            fun lazy(xs: Sequence<Int>, f: (Int,Int)->String): Sequence<String> =
                xs.zipWithNext<Int,String>(f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "zipWithNext"
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType])
            #expect(binding.parameterMapping == [0: 0])
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == ["kotlin.collections.zipWithNext", "kotlin.sequences.zipWithNext"])
    }

    @Test(arguments: [
        "fun invalid(xs: List<Int>) = xs.zipWithNext(1)",
        "fun invalid(xs: Sequence<Int>) = xs.zipWithNext(1)",
        "fun invalid(xs: Set<Int>) = xs.zipWithNext(1)",
    ])
    func rejectsScalarZipTransform(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func zipTransformPreservesFunctionValuesAndLexicalScalarOverloads() throws {
        let ctx = try semaContext(from: """
            package probe
            fun List<Int>.zipWithNext(a: Int): String = "list:" + a
            fun Sequence<Int>.zipWithNext(a: Int): String = "seq:" + a
            fun Set<Int>.zipWithNext(a: Int): String = "set:" + a
            fun a(xs: List<Int>, f:(Int,Int)->Int): List<Int> = xs.zipWithNext(f)
            fun b(xs: Sequence<Int>, f:(Int,Int)->Int): Sequence<Int> = xs.zipWithNext(f)
            fun c(xs: Set<Int>, f:(Int,Int)->Int): List<Int> = xs.zipWithNext(f)
            fun l(xs:List<Int>): String = xs.zipWithNext(3)
            fun s(xs:Sequence<Int>): String = xs.zipWithNext(4)
            fun e(xs:Set<Int>): String = xs.zipWithNext(5)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "zipWithNext"
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == [
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.sequences.zipWithNext", "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
        ])
    }

    @Test(arguments: [
        "fun invalid(xs: List<Int>, f:(Int)->Int) = xs.zipWithNext(f)",
        "fun invalid(xs: Sequence<Int>, f:(String,Int)->Int) = xs.zipWithNext(f)",
        "fun invalid(xs: Set<Int>, f:(Int,Int,Int)->Int) = xs.zipWithNext(f)",
    ])
    func rejectsInapplicableZipTransformFunctionValues(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func zipTransformFunctionValuesResolveAgainstParameterTypes() throws {
        let ctx = try semaContext(from: """
            package probe
            fun List<Int>.zipWithNext(f: (Int)->Int): String = "list:" + f(3)
            fun Sequence<Int>.zipWithNext(f: (String,Int)->Int): String = "seq:" + f("s",4)
            fun Set<Int>.zipWithNext(f: (Int,Int,Int)->Int): String = "set:" + f(1,2,3)
            fun a(xs: List<Int>, f:(Int,Int)->Int): List<Int> = xs.zipWithNext(f)
            fun b(xs: Sequence<Int>, f:(Int,Int)->Int): Sequence<Int> = xs.zipWithNext(f)
            fun c(xs: Set<Int>, f:(Int,Int)->Int): List<Int> = xs.zipWithNext(f)
            fun l(xs: List<Int>, f:(Int)->Int): String = xs.zipWithNext(f)
            fun s(xs: Sequence<Int>, f:(String,Int)->Int): String = xs.zipWithNext(f)
            fun e(xs: Set<Int>, f:(Int,Int,Int)->Int): String = xs.zipWithNext(f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "zipWithNext"
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == [
            "kotlin.collections.zipWithNext", "kotlin.collections.zipWithNext",
            "kotlin.sequences.zipWithNext", "probe.zipWithNext", "probe.zipWithNext", "probe.zipWithNext",
        ])
    }
}
