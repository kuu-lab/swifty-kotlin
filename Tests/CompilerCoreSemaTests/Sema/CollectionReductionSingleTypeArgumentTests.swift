@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionReductionSingleTypeArgumentTests {
    @Test
    func inheritedCollectionReductionsUseTheirDeclaredTypeArgumentCount() throws {
        // All authored left reductions use the ordinary two-type Iterable
        // declaration; local one-type overloads are still legal.
        let ctx = try semaContext(from: ["""
        package kotlin.collections
        private fun <T> MutableCollection<T>.reduceIndexed(operation: (Int,T,T)->T): T = null!!
        """, """
        fun badSet(x: Set<String>): Any? = x.reduceOrNull<Any> { a,b -> a }
        fun badCollection(x: Collection<String>): Any? = x.reduceIndexedOrNull<Any> { i,a,b -> a }
        fun badSafeSet(x: Set<String>?): Any? = x?.reduceIndexed<Any> { i,a,b -> a }
        fun badSafeCollection(x: Collection<String>?): Any? = x?.reduceOrNull<Any> { a,b -> a }
        fun badReduce(x: Set<String>): Any = x.reduce<Any> { a,b -> a }
        fun badIndexed(x: Collection<String>): Any = x.reduceIndexed<Any> { i,a,b -> a }
        fun badMutableSet(x: MutableSet<String>): Any? = x.reduceIndexedOrNull<Any> { i,a,b -> a }
        fun badMutableCollection(x: MutableCollection<String>): Any? = x.reduceOrNull<Any> { a,b -> a }
        fun unrelatedPrivateWrapper(x: MutableCollection<String>): Any = x.reduceIndexed<Any> { i,a,b -> a }
        fun listOrNull(x: List<String>): String? = x.reduceOrNull<String> { a,b -> a }
        fun badSafeListOrNull(x: List<String>?): String? = x?.reduceOrNull<String> { a,b -> a }
        fun listIndexed(x: List<String>): String = x.reduceIndexed<String> { i,a,b -> a }
        fun badSafeListIndexed(x: List<String>?): String? = x?.reduceIndexed<String> { i,a,b -> a }
        fun badListIndexedOrNull(x: List<String>): String? = x.reduceIndexedOrNull<String> { i,a,b -> a }
        fun listIndexedOrNull(x: List<String>?): String? = x?.reduceIndexedOrNull<String> { i,a,b -> a }
        fun badMutableListIndexed(x: MutableList<String>): String = x.reduceIndexed<String> { i,a,b -> a }
        fun badSafeMutableListIndexedOrNull(x: MutableList<String>?): String? = x?.reduceIndexedOrNull<String> { i,a,b -> a }

        fun validSet(x: Set<String>): Any? = x.reduceOrNull<Any,String> { a,b -> a }
        fun validCollection(x: Collection<String>): Any? = x.reduceIndexedOrNull<Any,String> { i,a,b -> a }
        fun validSafeSet(x: Set<String>?): Any? = x?.reduceIndexed<Any,String> { i,a,b -> a }
        fun validSafeCollection(x: Collection<String>?): Any? = x?.reduceOrNull<Any,String> { a,b -> a }
        fun validReduce(x: Set<String>): Any = x.reduce<Any,String> { a,b -> a }
        fun validIndexed(x: Collection<String>): Any = x.reduceIndexed<Any,String> { i,a,b -> a }
        fun validMutableSet(x: MutableSet<String>): Any? = x.reduceIndexedOrNull<Any,String> { i,a,b -> a }
        fun validMutableCollection(x: MutableCollection<String>): Any? = x.reduceOrNull<Any,String> { a,b -> a }
        fun validListOrNull(x: List<String>): Any? = x.reduceOrNull<Any,String> { a,b -> a }
        fun validSafeListOrNull(x: List<String>?): Any? = x?.reduceOrNull<Any,String> { a,b -> a }
        fun validListIndexed(x: List<String>): Any = x.reduceIndexed<Any,String> { i,a,b -> a }
        fun validSafeListIndexed(x: List<String>?): Any? = x?.reduceIndexed<Any,String> { i,a,b -> a }
        fun validListIndexedOrNull(x: List<String>): Any? = x.reduceIndexedOrNull<Any,String> { i,a,b -> a }
        fun validSafeListIndexedOrNull(x: List<String>?): Any? = x?.reduceIndexedOrNull<Any,String> { i,a,b -> a }
        fun validMutableListIndexed(x: MutableList<String>): Any = x.reduceIndexed<Any,String>(operation = { i,a,b -> a })
        fun validMutableListIndexedOrNull(x: MutableList<String>?): Any? = x?.reduceIndexedOrNull<Any,String>(operation = { i,a,b -> a })

        fun inferredSet(x: Set<String>): String? = x.reduceOrNull { a,b -> a }
        fun inferredCollection(x: Collection<String>): String = x.reduceIndexed { i,a,b -> a }
        fun inferredListOrNull(x: List<String>): String? = x.reduceOrNull { a,b -> a }
        fun inferredListIndexed(x: List<String>): String = x.reduceIndexed { i,a,b -> a }
        fun inferredListIndexedOrNull(x: List<String>?): String? = x?.reduceIndexedOrNull { i,a,b -> a }
        fun inferredMutableListIndexed(x: MutableList<String>): String = x.reduceIndexed { i,a,b -> a }
        fun inferredMutableListIndexedOrNull(x: MutableList<String>?): String? = x?.reduceIndexedOrNull { i,a,b -> a }

        fun localSet(x: Set<String>): String {
            fun <T> Set<String>.reduceOrNull(operation: (String,String)->T): String = "local"
            return x.reduceOrNull<String> { a,b -> b }
        }
        fun localCollection(x: Collection<String>?): String? {
            fun <T> Collection<String>.reduceIndexed(operation: (Int,String,String)->T): String = "local"
            return x?.reduceIndexed<String> { i,a,b -> b }
        }

        fun localList(x: List<String>): String {
            fun <T> List<String>.reduceOrNull(operation: (String,String)->T): String = "local"
            return x.reduceOrNull<String> { a,b -> b }
        }

        fun localListIndexed(x: List<String>): String {
            fun <T> List<String>.reduceIndexed(operation: (Int,String,String)->T): String = "local"
            return x.reduceIndexed<String> { i,a,b -> b }
        }
        fun localSafeListIndexed(x: List<String>?): String? {
            fun <T> List<String>.reduceIndexed(operation: (Int,String,String)->T): String = "local"
            return x?.reduceIndexed<String> { i,a,b -> b }
        }
        fun localListIndexedOrNull(x: List<String>): String {
            fun <T> List<String>.reduceIndexedOrNull(operation: (Int,String,String)->T): String = "local"
            return x.reduceIndexedOrNull<String> { i,a,b -> b }
        }
        fun localSafeListIndexedOrNull(x: List<String>?): String? {
            fun <T> List<String>.reduceIndexedOrNull(operation: (Int,String,String)->T): String = "local"
            return x?.reduceIndexedOrNull<String> { i,a,b -> b }
        }
        """], expecting: [.error(count: 17)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = Set(["reduce", "reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"].map(ctx.interner.intern))
        let calls = ast.arena.exprs.indices.compactMap { index -> (ExprID, SourceRange)? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, range), let .safeMemberCall(_, name, _, _, range):
                guard names.contains(name), ctx.sourceManager.origin(of: range.start.file) == .user else { return nil }
                return (id, range)
            default: return nil
            }
        }.sorted { $0.1.start.offset < $1.1.start.offset }
        try #require(calls.count == 47)
        for (id, range) in calls.prefix(17) {
            #expect(sema.bindings.callBinding(for: id) == nil)
            let diagnostics = ctx.errorDiagnostics.filter { diagnostic in
                guard let point = diagnostic.primaryRange?.start else { return false }
                return point.file == range.start.file
                    && point.offset >= range.start.offset && point.offset < range.end.offset
            }
            try #require(diagnostics.count == 1)
            #expect(diagnostics[0].code == "KSWIFTK-SEMA-0002")
        }
        for (index, row) in calls.dropFirst(17).prefix(23).enumerated() {
            let binding = try #require(sema.bindings.callBinding(for: row.0))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(classType) = sema.types.kind(of: receiver) else {
                Issue.record("Expected declared collection receiver")
                continue
            }
            #expect(sema.symbols.symbol(classType.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "Iterable"])
            #expect(signature.typeParameterSymbols.count == 2)
            #expect(binding.substitutedTypeArguments == [
                index < 16 ? sema.types.anyType : sema.types.stringType, sema.types.stringType,
            ])
            #expect(binding.parameterMapping == [0: 0])
        }
        for (id, _) in calls.suffix(7) {
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.flags.contains(.localFunction))
            #expect(binding.substitutedTypeArguments == [sema.types.stringType])
        }

    }
    @Test
    func bareListSingleTypeCompatibilityRemainsAvailable() throws {
        let ctx = try semaContext(from: """
        fun a(x: List<String>): String? = x.reduceOrNull<String> { a,b -> a }
        fun b(x: List<String>): String = x.reduceIndexed<String> { i,a,b -> a }
        fun c(x: List<String>?): String? = x?.reduceIndexedOrNull<String> { i,a,b -> a }
        """)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let names = Set(["reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"].map(ctx.interner.intern))
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return names.contains(name) ? id : nil
            default: return nil
            }
        }
        #expect(calls.count == 3)
        #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
    }

}
