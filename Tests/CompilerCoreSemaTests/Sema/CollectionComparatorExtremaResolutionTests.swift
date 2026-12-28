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
            guard case let .memberCall(_, name, _, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["maxWith", "maxWithOrNull", "minWith", "minWithOrNull"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!sema.symbols.isSyntheticStubSymbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            #expect(binding.parameterMapping == Dictionary(uniqueKeysWithValues: args.indices.map { ($0, $0) }))
            let expectedType: TypeID
            if symbol.fqName.first == ctx.interner.intern("probe") {
                expectedType = sema.types.stringType
            } else {
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
                expectedType = ctx.interner.resolve(name).hasSuffix("OrNull")
                    ? sema.types.makeNullable(sema.types.intType) : sema.types.intType
            }
            #expect(sema.bindings.exprType(for: id) == expectedType)
        }
        #expect(targets.sorted() == [
            "kotlin.collections.maxWith", "kotlin.collections.maxWithOrNull",
            "kotlin.collections.minWith", "kotlin.collections.minWithOrNull",
            "probe.maxWith", "probe.minWith",
        ])
    }
}
