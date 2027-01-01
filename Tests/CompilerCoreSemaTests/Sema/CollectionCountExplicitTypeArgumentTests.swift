@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionCountExplicitTypeArgumentTests {
    @Test
    func canonicalCountUsesDeclaredExplicitTypeArguments() throws {
        // The actual authored List/Iterable/Sequence declarations share a
        // large source closure. Use one full-source context for all controls.
        let ctx = try semaContext(from: """
        fun badList(x: List<Int>): Int = x.count<String>()
        fun badListArity(x: List<Int>?): Int? = x?.count<Int, String>()
        fun badSet(x: Set<Int>): Int = x.count<Int, String>()
        fun badSequence(x: Sequence<Int>): Int = x.count<String>()
        fun badSequenceArity(x: Sequence<Int>?): Int? = x?.count<Int, String>()
        fun badCollection(x: Collection<Int>?): Int? = x?.count<String>()

        fun list(x: List<Int>): Int = x.count<Int>()
        fun set(x: Set<Int>): Int = x.count<Int>()
        fun sequence(x: Sequence<Int>?): Int? = x?.count<Int>()
        fun collection(x: Collection<Int>?): Int? = x?.count<Int>()
        fun widenedList(x: List<Int>?): Int? = x?.count<Any>()
        fun widenedSequence(x: Sequence<Int>): Int = x.count<Any>()

        fun lexicalList(x: List<Int>): String {
            fun <T> List<Int>.count(): String = "local"
            return x.count<String>()
        }
        fun lexicalSafeList(x: List<Int>?): Int? {
            fun <T> List<Int>.count(): Int = 991
            return x?.count<String>()
        }
        fun lexicalCollection(x: Collection<Int>): String {
            fun <T> Collection<Int>.count(): String = "local"
            return x.count<String>()
        }
        fun lexicalSequence(x: Sequence<Int>?): Int? {
            fun <T> Sequence<Int>.count(): Int = 991
            return x?.count<String>()
        }

        fun ordinaryList(x: List<Int>): Int = x.count()
        fun ordinarySequence(x: Sequence<Int>?): Int? = x?.count()
        fun predicateList(x: List<Int>): Int = x.count { it > 0 }
        fun predicateSequence(x: Sequence<Int>?): Int? = x?.count { it > 0 }
        """, expecting: [.error(count: 6)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, SourceRange)? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, range), let .safeMemberCall(_, name, _, _, range):
                guard name == ctx.interner.intern("count"),
                      ctx.sourceManager.origin(of: range.start.file) == .user
                else { return nil }
                return (id, range)
            default: return nil
            }
        }.sorted { $0.1.start.offset < $1.1.start.offset }
        try #require(calls.count == 20)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        for (id, range) in calls.prefix(6) {
            #expect(sema.bindings.callBinding(for: id) == nil)
            #expect(diagnostics.contains { diagnostic in
                guard let point = diagnostic.primaryRange?.start else { return false }
                return point.file == range.start.file
                    && point.offset >= range.start.offset && point.offset < range.end.offset
            })
        }
        for (index, row) in calls.dropFirst(6).prefix(6).enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: row.0))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let pkg = (index == 2 || index == 5) ? "sequences" : "collections"
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", pkg, "count"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.substitutedTypeArguments == [index >= 4 ? sema.types.anyType : sema.types.intType])
            #expect(binding.parameterMapping.isEmpty)
        }
        for (id, _) in calls.dropFirst(12).prefix(4) {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.flags.contains(.localFunction))
            #expect(binding.substitutedTypeArguments == [sema.types.stringType])
        }
    }

    @Test
    func bareListCountAndLocalGenericBindingRemainAvailableWithoutSequenceCount() throws {
        let ctx = try semaContext(from: """
        fun list(x: List<Int>): Int = x.count<Int>()
        fun sequence(x: Sequence<Int>?): Int? = x?.count<Int>()
        fun plainList(x: List<Int>): Int = x.count()
        fun plainSequence(x: Sequence<Int>?): Int? = x?.count()
        fun local(x: List<Int>?): String? {
            fun <T> List<Int>.count(): String = "local"
            return x?.count<String>()
        }
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "count", count: 2)],
            includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let bindings = ast.arena.exprs.indices.compactMap { index -> CallBinding? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .safeMemberCall(_, name, _, _, _) = ast.arena.expr(id),
                  name == ctx.interner.intern("count")
            else { return nil }
            return sema.bindings.callBinding(for: id)
        }
        let local = try #require(bindings.first { binding in
            sema.symbols.symbol(binding.chosenCallee)?.flags.contains(.localFunction) == true
        })
        #expect(local.substitutedTypeArguments == [sema.types.stringType])
    }
}
