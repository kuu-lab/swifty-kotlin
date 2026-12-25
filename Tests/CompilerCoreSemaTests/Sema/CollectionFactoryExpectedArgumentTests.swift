@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CollectionFactoryExpectedArgumentTests {
    @Test
    func expectedCollectionTypeDoesNotOverrideIncompatibleArguments() throws {
        let ctx = try semaContext(from: """
        fun a(): Set<String> = setOf(1)
        fun b(): Set<String> = setOfNotNull(1)
        fun c(): MutableSet<String> = mutableSetOf(1)
        fun d(): HashSet<String> = hashSetOf(1)
        fun e(): LinkedHashSet<String> = linkedSetOf(1)
        fun f(): List<String> = listOfNotNull(1)
        fun g(): MutableMap<String,String> = mutableMapOf(1 to "value")
        fun h(): HashMap<String,String> = hashMapOf(1 to "value")
        fun i(): LinkedHashMap<String,String> = linkedMapOf(1 to "value")
        fun j(): MutableMap<Long,String> = mutableMapOf(1 to "value")
        fun k(): HashMap<Long,String> = hashMapOf(2 to "value")
        fun l(): LinkedHashMap<Long,String> = linkedMapOf(3 to "value")
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0469").count == 12)
    }

    @Test
    func compatibleElementsRetainContextualLiteralsAndVarargs() throws {
        let ctx = try semaContext(from: """
        fun a(): Set<Long> = setOf(1, 2)
        fun b(): Set<String> = setOfNotNull("a", null, "b")
        fun c(): MutableSet<String> = mutableSetOf("c")
        fun d(): HashSet<String> = hashSetOf("d")
        fun e(): LinkedHashSet<String> = linkedSetOf("e")
        fun f(): List<Long> = listOfNotNull(1, null, 2)
        fun g(): MutableMap<Int,String> = mutableMapOf(1 to "g")
        fun h(): HashMap<Int,String> = hashMapOf(2 to "h")
        fun i(): LinkedHashMap<Int,String> = linkedMapOf(3 to "i")
        fun j(): Set<Int> = setOf(*arrayOf(4, 5))
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = Set(["setOf", "setOfNotNull", "mutableSetOf", "hashSetOf", "linkedSetOf",
                         "listOfNotNull", "mutableMapOf", "hashMapOf", "linkedMapOf"].map(ctx.interner.intern))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            guard case let .call(callee, _, _, range) = ast.arena.exprs[index],
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  names.contains(name),
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }
        #expect(calls.count == 10)
        for call in calls {
            let selected = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(selected))
            #expect(symbol.fqName.starts(with: ["kotlin", "collections"].map(ctx.interner.intern)))
        }
    }
}
