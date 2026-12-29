#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowTransformResolutionTests {
    @Test(arguments: ["transform", "transformLatest"])
    func visibleTransformInfersOutputThroughItsSuspendCollectorReceiver(name: String) throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.FlowCollector
        import kotlinx.coroutines.flow.\(name)
        import kotlinx.coroutines.flow.\(name) as trans

        suspend fun FlowCollector<String>.formatter(value: Int) { emit(value.toString()) }
        fun ref(source: Flow<Int>): Flow<String> = source.\(name)(FlowCollector<String>::formatter)
        fun alias(source: Flow<Int>): Flow<String> = source.trans { emit(it.toString()) }
        fun safe(source: Flow<Int>?): Flow<String>? = source?.\(name)<Int, String> { emit(it.toString()) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let qualifiedName = ["kotlinx", "coroutines", "flow", name].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == qualifiedName
        }
        #expect(bindings.count == 3)
        #expect(bindings.allSatisfy {
            $0.substitutedTypeArguments == [sema.types.intType, sema.types.stringType]
        })
    }

    @Test(arguments: ["transform", "transformLatest"], [true, false])
    func missingImportDoesNotInventATransformMember(name: String, includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>): Flow<String> = source.\(name) { _: Int -> }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }

    @Test func usesVisibleUserExtensionAndKeepsMemberPrecedence() throws {
        let ctx = try semaContext(from: """
        package sample
        import kotlinx.coroutines.flow.Flow
        class Tape<T> { fun transform(action: (T) -> Unit): String = "member" }
        class Collector<T> { fun emit(value: T) {} }
        fun <T, R> Tape<T>.rewrite(action: suspend Collector<R>.(T) -> Unit): Tape<R> = Tape<R>()
        fun <T, R> Tape<T>.transform(action: suspend Collector<R>.(T) -> Unit): Tape<R> = Tape<R>()
        fun Flow<Int>.transform(action: (Int) -> Unit): String = "local"
        fun user(source: Flow<Int>): String = source.transform { _: Int -> }
        fun builder(source: Tape<Int>): Tape<String> = source.rewrite { emit(it.toString()) }
        fun member(source: Tape<Int>): String = source.transform { _: Int -> }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test func collectLatestBindsTheDeclaredSuspendAction() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.collectLatest
        import kotlinx.coroutines.flow.collectLatest as newest

        suspend fun action(value: Int) { println(value) }
        suspend fun direct(source: Flow<Int>) { source.collectLatest(action = ::action) }
        suspend fun safe(source: Flow<Int>?): Unit? = source?.newest { _: Int -> }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let qualifiedName = ["kotlinx", "coroutines", "flow", "collectLatest"].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == qualifiedName
        }
        #expect(bindings.count == 2)
        #expect(bindings.allSatisfy {
            $0.substitutedTypeArguments == [sema.types.intType] && $0.parameterMapping == [0: 0]
        })
    }

    @Test(arguments: [true, false])
    func missingImportDoesNotInventCollectLatest(includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        suspend fun missing(source: Flow<Int>) { source.collectLatest { _: Int -> } }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }

    @Test(arguments: ["flatMapLatest", "flatMapConcat", "flatMapMerge"])
    func flatMapUsesTheDeclaredFlowReturningTransform(name: String) throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.\(name)
        import kotlinx.coroutines.flow.\(name) as latest
        import kotlinx.coroutines.flow.flowOf

        suspend fun format(value: Int): Flow<String> = flowOf(value.toString())
        fun direct(source: Flow<Int>): Flow<String> = source.\(name)(transform = ::format)
        fun safe(source: Flow<Int>?): Flow<String>? = source?.latest<Int, String> { flowOf(it.toString()) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let qualifiedName = ["kotlinx", "coroutines", "flow", name].map(ctx.interner.intern)
        let bindings = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == qualifiedName
        }
        #expect(bindings.count == 2)
        #expect(bindings.allSatisfy {
            $0.substitutedTypeArguments == [sema.types.intType, sema.types.stringType] && $0.parameterMapping == [0: 0]
        })
    }

    @Test(arguments: ["flatMapLatest", "flatMapConcat", "flatMapMerge"], [true, false])
    func missingImportDoesNotInventFlatMap(name: String, includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>) { source.\(name) { source } }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }

    @Test func flatMapMergeBindsNamedConcurrencyIndependentlyOfArgumentOrder() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.flatMapMerge
        import kotlinx.coroutines.flow.flowOf

        suspend fun format(value: Int): Flow<String> = flowOf(value.toString())
        fun merge(source: Flow<Int>): Flow<String> =
            source.flatMapMerge(transform = ::format, concurrency = 1)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let qualifiedName = ["kotlinx", "coroutines", "flow", "flatMapMerge"].map(ctx.interner.intern)
        let binding = try #require(sema.bindings.callBindings.values.first {
            sema.symbols.symbol($0.chosenCallee)?.fqName == qualifiedName
        })
        #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType])
        #expect(binding.parameterMapping == [0: 1, 1: 0])
    }

    @Test func filterBindsTheDeclaredSuspendPredicate() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.filter
        import kotlinx.coroutines.flow.filter as keep

        suspend fun even(value: Int): Boolean = value % 2 == 0
        fun filterRef(source: Flow<Int>): Flow<Int> = source.filter(predicate = ::even)
        fun filterSafe(source: Flow<Int>?): Flow<Int>? = source?.keep { it > 0 }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let qualifiedName = ["kotlinx", "coroutines", "flow", "filter"].map(ctx.interner.intern)
        let calls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == qualifiedName
        }
        #expect(calls.count == 2)
        #expect(calls.allSatisfy {
            $0.substitutedTypeArguments == [sema.types.intType] && $0.parameterMapping == [0: 0]
        })
    }

    @Test(arguments: ["filter", "map"], [true, false])
    func missingImportDoesNotInventFlowMapOrFilter(name: String, includeStdlib: Bool) throws {
        _ = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        fun missing(source: Flow<Int>) { source.\(name) { _: Int -> true } }
        """, expecting: [.error("KSWIFTK-SEMA-0024")],
            includeStdlib: includeStdlib, allowDefaultStdlibLibrary: includeStdlib)
    }

    @Test func mapBindsTheDeclaredSuspendTransformAndResultType() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.map
        import kotlinx.coroutines.flow.map as formatted

        suspend fun label(value: Int): String = value.toString()
        fun direct(source: Flow<Int>): Flow<String> = source.map(transform = ::label)
        fun safe(source: Flow<Int>?): Flow<String>? = source?.formatted<Int, String> { it.toString() }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let qualifiedName = ["kotlinx", "coroutines", "flow", "map"].map(ctx.interner.intern)
        let calls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == qualifiedName
        }
        #expect(calls.count == 2)
        #expect(calls.allSatisfy {
            $0.substitutedTypeArguments == [sema.types.intType, sema.types.stringType] && $0.parameterMapping == [0: 0]
        })
    }

    @Test func collectBindsBothDeclaredCollectorForms() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.Flow
        import kotlinx.coroutines.flow.FlowCollector
        import kotlinx.coroutines.flow.collect
        import kotlinx.coroutines.flow.collect as observe

        class Recorder : FlowCollector<Int> {
            override suspend fun emit(value: Int) {}
        }
        suspend fun callback(value: Int) {}
        suspend fun witness(source: Flow<Int>, nullable: Flow<Int>?) {
            source.collect(collector = Recorder())
            source.collect(collector = ::callback)
            nullable?.observe { _: Int -> }
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let sema = try #require(ctx.sema)
        let qualifiedName = ["kotlinx", "coroutines", "flow", "collect"].map(ctx.interner.intern)
        let calls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == qualifiedName
        }
        #expect(calls.count == 3)
        #expect(Set(calls.map(\.chosenCallee)).count == 2)
        #expect(calls.allSatisfy { $0.parameterMapping == [0: 0] })
    }

    @Test
    func vendoredFlowNominalOwnsBothDeclaredCollectReferences() throws {
        let ctx = try semaContext(from: """
        package kotlinx.coroutines.flow
        public interface Flow<out T> {
            suspend fun collect(collector: FlowCollector<T>)
        }
        public fun interface FlowCollector<in T> {
            suspend fun emit(value: T)
        }
        public suspend fun <T> Flow<T>.collect(collector: suspend (T) -> Unit) {}
        fun <T> reference(source: Flow<T>): suspend (suspend (T) -> Unit) -> Unit = source::collect
        fun <T> memberReference(source: Flow<T>): suspend (FlowCollector<T>) -> Unit = source::collect
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let packageFQName = ["kotlinx", "coroutines", "flow"].map(ctx.interner.intern)
        let ownerFQName = packageFQName + [ctx.interner.intern("Flow")]
        let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
        #expect(sema.symbols.lookupAll(fqName: ownerFQName).count == 1)
        #expect(sema.symbols.isSourceBackedSymbol(owner))
        #expect(!sema.symbols.isSyntheticStubSymbol(owner))
        let memberFQName = ownerFQName + [ctx.interner.intern("collect")]
        let extensionFQName = packageFQName + [ctx.interner.intern("collect")]
        #expect(sema.symbols.lookupAll(fqName: memberFQName).count == 1)
        var selections: [SymbolID] = []
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            guard case let .callableRef(_, member, _) = ast.arena.expr(id),
                  ctx.interner.resolve(member) == "collect"
            else { continue }
            let selected = try #require(sema.bindings.callableReferenceBinding(for: id)?.chosenCallee
                ?? sema.bindings.identifierSymbol(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(selected))
            #expect(!sema.symbols.isSyntheticStubSymbol(selected))
            selections.append(selected)
        }
        #expect(selections.count == 2)
        #expect(selections.compactMap { sema.symbols.symbol($0)?.fqName } == [extensionFQName, memberFQName])
    }

    @Test
    func absentFlowDeclarationRetainsBootstrapCollectReference() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.flow.*
        fun reference(source: Flow<Int>): suspend (suspend (Int) -> Unit) -> Unit = source::collect
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let refs = ast.arena.exprs.indices.compactMap { i -> SymbolID? in
            let id = ExprID(rawValue: Int32(i))
            guard case .callableRef = ast.arena.expr(id) else { return nil }
            return sema.bindings.callableReferenceBinding(for: id)?.chosenCallee
                ?? sema.bindings.identifierSymbol(for: id)
        }
        let reference = try #require(refs.first)
        #expect(refs.count == 1)
        #expect(sema.symbols.isSyntheticStubSymbol(reference))
        #expect(sema.symbols.externalLinkName(for: reference) == "kk_flow_collect")
    }

}
#endif
