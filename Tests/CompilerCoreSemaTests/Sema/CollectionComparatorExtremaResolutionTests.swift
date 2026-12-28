@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionComparatorExtremaResolutionTests {
    @Test(arguments: [
        "listOf(1,2).maxWith(1)",
        "listOf(1,2).minWith(1)",
        "listOf(1,2).maxWithOrNull(1)",
        "listOf(1,2).minWithOrNull(1)",
        "listOf(1,2).maxWith()",
        "listOf(1,2).minWith(1,2)",
        "setOf(1,2).maxWith(1)", "setOf(1,2).minWith(1)",
        "setOf(1,2).maxWithOrNull(1)", "setOf(1,2).minWithOrNull(1)",
        "setOf(1,2).maxWith()", "setOf(1,2).minWith(1,2)",
    ])
    func requiresApplicableComparatorOverload(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["List", "Set"])
    func selectsComparatorValueAndLexicalOverloads(receiver: String) throws {
        let factory = receiver == "List" ? "listOf" : "setOf"
        let ctx = try semaContext(from: """
        package probe
        fun \(receiver)<Int>.maxWith(a: Int): String = "max:" + a
        fun \(receiver)<Int>.minWith(a: Int, b: Int): String = "min:" + (a+b)
        fun maximum(comparator: Comparator<Int>): Int = \(factory)(1,3,2).maxWith(comparator)
        fun minimum(comparator: Comparator<Int>): Int = \(factory)(1,3,2).minWith(comparator)
        fun maximumOrNull(comparator: Comparator<Int>): Int? =
            \(factory)(1,3,2).maxWithOrNull(comparator)
        fun minimumOrNull(comparator: Comparator<Int>): Int? =
            \(factory)(1,3,2).minWithOrNull(comparator)
        fun ownMax(): String = \(factory)(1,2).maxWith(7)
        fun ownMin(): String = \(factory)(1,2).minWith(2,3)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["maxWith", "maxWithOrNull", "minWith", "minWithOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.maxWith", "kotlin.collections.maxWithOrNull",
            "kotlin.collections.minWith", "kotlin.collections.minWithOrNull",
            "probe.maxWith", "probe.minWith",
        ])
    }

    @Test
    func sequenceComparatorUnusualArityUsesDeclaredApplicability() throws {
        let ctx = try semaContext(from: """
        package probe
        fun Sequence<Int>.maxWith(marker: Int, action: (Int) -> String): String = action(marker)
        fun Sequence<Int>.minWith(marker: Int, action: (Int) -> String): String = action(marker)
        fun Sequence<Int>.maxWithOrNull(marker: Int, action: (Int) -> String): String = action(marker)
        fun Sequence<Int>.minWithOrNull(marker: Int, action: (Int) -> String): String = action(marker)
        fun own(values: Sequence<Int>) {
            val a: String = values.maxWith(1) { it.toString() }
            val b: String = values.minWith(2) { it.toString() }
            val c: String = values.maxWithOrNull(3) { it.toString() }
            val d: String = values.minWithOrNull(4) { it.toString() }
        }
        fun bad(badValues: Sequence<Int>) {
            badValues.maxWith()
            badValues.minWith(1, 2, 3)
            badValues.maxWithOrNull()
            badValues.minWithOrNull(1, 2, 3)
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["maxWith", "minWith", "maxWithOrNull", "minWithOrNull"].contains(ctx.interner.resolve(name))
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
            #expect(binding.parameterMapping == [0: 0, 1: 1])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
        }
        #expect(targets.sorted() == ["probe.maxWith", "probe.maxWithOrNull", "probe.minWith", "probe.minWithOrNull"])
        #expect(invalidRanges.count == 4)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(range.start.offset) }
        })
    }

}
