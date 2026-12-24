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

    @Test(arguments: ["(String,Int,Int)->Int", "(Int,Int,Int)->String", "(Int,String,Int)->Int", "Int"])
    func sequenceFoldIndexedRequiresApplicableNamedOperation(operation: String) throws {
        _ = try semaContext(from: """
            fun invalid(xs:Sequence<Int>, f:\(operation)) = xs.foldIndexed(0,f)
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func sequenceFoldIndexedPreservesAccumulatorAndLexicalSelection() throws {
        let ctx = try semaContext(from: """
            package probe
            fun Sequence<Int>.foldIndexed(initial:Int, f:(String,Int,Int)->Int):String = "own:" + f("abc",initial,2)
            fun Sequence<Int>.foldIndexed(initial:Int, f:Int):String = "scalar:" + f
            fun a(xs:Sequence<Int>, f:(Int,Int,Int)->Int):Int = xs.foldIndexed(0,f)
            fun b(xs:Sequence<Int>, f:(String,Int,Int)->Int):String = xs.foldIndexed(0,f)
            fun c(xs:Sequence<Int>, f:(Int,Any,Int)->Any) = xs.foldIndexed(0,f)
            fun d(xs:Sequence<Int>, f:Int):String = xs.foldIndexed(0,f)
            fun e(xs:Sequence<Int>, initial:String, f:(Int,String,Int)->String):String = xs.foldIndexed(initial,f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "foldIndexed"
        }
        var targets: [String] = []
        var results: [TypeID] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            results.append(try #require(sema.bindings.exprType(for: call)))
        }
        #expect(targets.sorted() == [
            "kotlin.sequences.foldIndexed", "kotlin.sequences.foldIndexed", "kotlin.sequences.foldIndexed",
            "probe.foldIndexed", "probe.foldIndexed",
        ])
        #expect(results.contains(sema.types.anyType))
    }
}
