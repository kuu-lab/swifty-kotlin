@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionSelectorComparatorExtremaResolutionTests {
    @Test(arguments: [
        "listOf(1,2).maxOfWith(1) { it }",
        "listOf(1,2).minOfWith(1) { it }",
        "listOf(1,2).maxOfWithOrNull(1) { it }",
        "listOf(1,2).minOfWithOrNull(1) { it }",
        "listOf(1,2).maxOfWith(1,2)",
        "listOf(1,2).minOfWith()",
        "setOf(1,2).maxOfWith(1) { it }",
        "setOf(1,2).minOfWith(1) { it }",
        "setOf(1,2).maxOfWithOrNull(1) { it }",
        "setOf(1,2).minOfWithOrNull(1) { it }",
        "setOf(1,2).maxOfWith(1,2)",
        "setOf(1,2).minOfWith()",
    ])
    func requiresApplicableComparatorAndSelector(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["List", "Set"])
    func selectsSourceAndLexicalSelectorComparatorOverloads(receiver: String) throws {
        let factory = receiver == "List" ? "listOf" : "setOf"
        let ctx = try semaContext(from: """
        package probe
        fun \(receiver)<Int>.maxOfWith(a: Int, selector: (Int)->Int): String = "own:" + (a+selector(1))
        fun \(receiver)<Int>.minOfWith(a: Int): String = "min:" + a
        fun maximum(comparator: Comparator<Int>): Int =
            \(factory)(1,3,2).maxOfWith(comparator) { it*2 }
        fun minimum(comparator: Comparator<Int>, selector: (Int)->Int): Int =
            \(factory)(1,3,2).minOfWith(comparator, selector)
        fun maximumOrNull(comparator: Comparator<Int>, selector: (Int)->Int): Int? =
            \(factory)(1,3,2).maxOfWithOrNull(comparator, selector)
        fun minimumOrNull(comparator: Comparator<Int>): Int? =
            \(factory)(1,3,2).minOfWithOrNull(comparator) { it*2 }
        fun ownMax(): String = \(factory)(1,2).maxOfWith(7) { it*2 }
        fun ownMin(): String = \(factory)(1,2).minOfWith(3)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["maxOfWith", "maxOfWithOrNull", "minOfWith", "minOfWithOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.maxOfWith", "kotlin.collections.maxOfWithOrNull",
            "kotlin.collections.minOfWith", "kotlin.collections.minOfWithOrNull",
            "probe.maxOfWith", "probe.minOfWith",
        ])
    }

    @Test
    func collectionMinimumExtremaUnusualArityUsesDeclaredApplicability() throws {
        let ctx = try semaContext(from: """
        package probe
        fun Collection<Int>.minWith(marker: Int, action: (Int) -> String): String = action(marker)
        fun Collection<Int>.minWithOrNull(marker: Int, action: (Int) -> String): String = action(marker)
        fun Collection<Int>.minOfWith(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun Collection<Int>.minOfWithOrNull(marker: Int, extra: Int, action: (Int) -> String): String = action(marker + extra)
        fun own(values: Collection<Int>) {
            val a: String = values.minWith(1) { it.toString() }
            val b: String = values.minWithOrNull(2) { it.toString() }
            val c: String = values.minOfWith(3, 4) { it.toString() }
            val d: String = values.minOfWithOrNull(5, 6) { it.toString() }
        }
        fun bad(badValues: Collection<Int>) {
            badValues.minWith()
            badValues.minWithOrNull(1, 2, 3)
            badValues.minOfWith()
            badValues.minOfWithOrNull(1, 2, 3, 4)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, arguments, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["minWith", "minWithOrNull", "minOfWith", "minOfWithOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "badValues" {
                invalidRanges.append(range)
                #expect(ctx.errorDiagnostics.contains { error in
                    ["KSWIFTK-SEMA-0002", "KSWIFTK-SEMA-0024", "KSWIFTK-SEMA-0480"].contains(error.code)
                        && error.primaryRange.map { range.contains($0.start.offset) } == true
                })
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            #expect(binding.parameterMapping == Dictionary(uniqueKeysWithValues: arguments.indices.map { ($0, $0) }))
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
        }
        #expect(targets.sorted() == ["probe.minOfWith", "probe.minOfWithOrNull", "probe.minWith", "probe.minWithOrNull"])
        #expect(invalidRanges.count == 4)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(range.start.offset) }
        })
    }

}
