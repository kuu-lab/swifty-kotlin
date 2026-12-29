@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache
import Testing

@Suite
struct LegacyAtomicValueSourceTests {

    @Test
    func mutableAccessorOwnershipRequiresActualBundledNominalProperty() throws {
        let bundled = """
            package ownership
            class Box {
                var computed: Int
                    get() = 0
                    set(value) { println(value) }
                val readOnly: Int get() = 0
                var stored: Int = 0
                private var hidden: Int
                    get() = 0
                    set(value) { println(value) }
                var privateSetter: Int
                    get() = 0
                    private set(value) { println(value) }
                fun method(): Int = 0
                class Nested {
                    var computed: Int
                        get() = 0
                        set(value) { println(value) }
                }
            }
            var Box.extensionProperty: Int
                get() = 0
                set(value) { println(value) }
            """
        let user = """
            package ownership
            class UserBox {
                var computed: Int
                    get() = 0
                    set(value) { println(value) }
            }
            """
        let ctx = makeCompilationContext(inputs: [], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: "__bundled_ownership.kt", contents: Data(bundled.utf8), origin: .bundledStdlib)
        _ = ctx.sourceManager.addFile(path: "user-ownership.kt", contents: Data(user.utf8), origin: .user)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        #expect(!ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let index = BundledDeclarationIndex.build(
            ast: ast, symbols: SymbolTable(), types: TypeSystem(),
            sourceManager: ctx.sourceManager, interner: ctx.interner,
            includeUserSources: true
        )
        let box = ["ownership", "Box"].map(ctx.interner.intern)
        let nested = box + [ctx.interner.intern("Nested")]
        let userBox = ["ownership", "UserBox"].map(ctx.interner.intern)
        let computed = ctx.interner.intern("computed")
        #expect(index.containsSourceComputedMutableMemberProperty(ownerFQName: box, name: computed))
        #expect(index.containsSourceComputedMutableMemberProperty(ownerFQName: nested, name: computed))
        #expect(index.contains(ownerFQName: userBox, name: computed, arity: 0))
        #expect(!index.containsSourceComputedMutableMemberProperty(ownerFQName: userBox, name: computed))
        for name in ["readOnly", "stored", "hidden", "privateSetter", "method", "extensionProperty"] {
            let member = ctx.interner.intern(name)
            #expect(index.contains(ownerFQName: box, name: member, arity: 0), "\(name)")
            #expect(!index.containsSourceComputedMutableMemberProperty(ownerFQName: box, name: member), "\(name)")
        }
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func legacyNumericAtomicsUseOrdinaryMembersAndExplicitAliases(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            import kotlin.concurrent.AtomicInt
            import kotlin.concurrent.AtomicLong
            import kotlin.concurrent.compareAndExchange as aliasCAX
            import kotlin.concurrent.get as aliasGet
            import kotlin.concurrent.set as aliasSet
            import kotlin.concurrent.getAndSet as aliasSwap
            import kotlin.concurrent.incrementAndGet as aliasInc
            import kotlin.concurrent.decrementAndGet as aliasDec
            import kotlin.concurrent.addAndGet as aliasAddNew
            import kotlin.concurrent.fetchAndAdd as aliasAddOld
            import kotlin.concurrent.fetchAndIncrement as aliasIncOld
            import kotlin.concurrent.fetchAndDecrement as aliasDecOld
            import kotlin.concurrent.compareAndSet as aliasCAS
            import kotlin.concurrent.getAndUpdate as aliasUpdateOld
            import kotlin.concurrent.updateAndGet as aliasUpdateNew
            import kotlin.concurrent.fetchAndUpdate as aliasFetchUpdate
            fun ints(a: AtomicInt) {
                a.compareAndExchange(expectedValue = 1, newValue = 1)
                a.get()
                a.set(value = 1)
                a.getAndSet(newValue = 1)
                a.incrementAndGet()
                a.decrementAndGet()
                a.addAndGet(delta = 1)
                a.fetchAndAdd(delta = 1)
                a.fetchAndIncrement()
                a.fetchAndDecrement()
                a.compareAndSet(expectedValue = 1, newValue = 1)
                a.getAndUpdate(transform = { it + 1 })
                a.updateAndGet(transform = { it + 1 })
                a.fetchAndUpdate(transform = { it + 1 })
                a.aliasCAX(expectedValue = 1, newValue = 1)
                a.aliasGet()
                a.aliasSet(value = 1)
                a.aliasSwap(newValue = 1)
                a.aliasInc()
                a.aliasDec()
                a.aliasAddNew(delta = 1)
                a.aliasAddOld(delta = 1)
                a.aliasIncOld()
                a.aliasDecOld()
                a.aliasCAS(expectedValue = 1, newValue = 1)
                a.aliasUpdateOld(transform = { it + 1 })
                a.aliasUpdateNew(transform = { it + 1 })
                a.aliasFetchUpdate(transform = { it + 1 })
            }
            fun longs(a: AtomicLong) {
                a.compareAndExchange(expectedValue = 1L, newValue = 1L)
                a.get()
                a.set(value = 1L)
                a.getAndSet(newValue = 1L)
                a.incrementAndGet()
                a.decrementAndGet()
                a.addAndGet(delta = 1L)
                a.fetchAndAdd(delta = 1L)
                a.fetchAndIncrement()
                a.fetchAndDecrement()
                a.compareAndSet(expectedValue = 1L, newValue = 1L)
                a.getAndUpdate(transform = { it + 1L })
                a.updateAndGet(transform = { it + 1L })
                a.fetchAndUpdate(transform = { it + 1L })
                a.aliasCAX(expectedValue = 1L, newValue = 1L)
                a.aliasGet()
                a.aliasSet(value = 1L)
                a.aliasSwap(newValue = 1L)
                a.aliasInc()
                a.aliasDec()
                a.aliasAddNew(delta = 1L)
                a.aliasAddOld(delta = 1L)
                a.aliasIncOld()
                a.aliasDecOld()
                a.aliasCAS(expectedValue = 1L, newValue = 1L)
                a.aliasUpdateOld(transform = { it + 1L })
                a.aliasUpdateNew(transform = { it + 1L })
                a.aliasFetchUpdate(transform = { it + 1L })
            }
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let package = ["kotlin", "concurrent"].map(ctx.interner.intern)
        let names = KnownCompilerNames(interner: ctx.interner)
        var owners: Set<SymbolID> = []
        for kind in ["AtomicInt", "AtomicLong"] {
            let fqName = package + [ctx.interner.intern(kind)]
            owners.insert(try #require(sema.symbols.lookupNominal(fqName: fqName)))
            #expect(names.atomicScalarFactoryFQNames.contains(fqName))
            #expect(!names.atomicMigrationReceiverFQNames.contains(fqName))
        }
        for (name, alias) in [
            ("compareAndExchange", "aliasCAX"),
            ("get", "aliasGet"),
            ("set", "aliasSet"),
            ("getAndSet", "aliasSwap"),
            ("incrementAndGet", "aliasInc"),
            ("decrementAndGet", "aliasDec"),
            ("addAndGet", "aliasAddNew"),
            ("fetchAndAdd", "aliasAddOld"),
            ("fetchAndIncrement", "aliasIncOld"),
            ("fetchAndDecrement", "aliasDecOld"),
            ("compareAndSet", "aliasCAS"),
            ("getAndUpdate", "aliasUpdateOld"),
            ("updateAndGet", "aliasUpdateNew"),
            ("fetchAndUpdate", "aliasFetchUpdate"),
        ] {
            for spelling in [name, alias] {
                let calls = memberCallExprIDs(named: spelling, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                #expect(calls.count == 2)
                for call in calls {
                    let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                    #expect(mode.matchesOrigin(of: chosen, in: ctx))
                    if spelling == name {
                        let owner = try #require(sema.symbols.parentSymbol(for: chosen))
                        #expect(owners.contains(owner))
                    } else {
                        #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(name)])
                    }
                }
            }
        }
    }

    enum StdlibMode: CaseIterable {
        case none
        case source
        case artifact
    }

    @Test(arguments: StdlibMode.allCases)
    func legacyAtomicValuesPreserveTheirGetterAndSetterRoutes(mode: StdlibMode) throws {
        if mode == .artifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let source = """
        import kotlin.concurrent.AtomicInt
        import kotlin.concurrent.AtomicLong
        import kotlin.concurrent.AtomicReference
        fun ints(atomic: AtomicInt, next: Int): Int {
            val before = atomic.value
            atomic.value = next
            return before
        }
        fun longs(atomic: AtomicLong, next: Long): Long {
            val before = atomic.value
            atomic.value = next
            return before
        }
        fun refs(atomic: AtomicReference<String?>, next: String?): String? {
            val before = atomic.value
            atomic.value = next
            return before
        }
        """
        let ctx = try kirContext(
            from: source,
            emit: mode == .none ? .kirDump : .object,
            includeStdlib: mode != .none,
            allowDefaultStdlibLibrary: mode == .artifact
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == (mode == .artifact))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let module = try #require(ctx.kir)

        for (ownerName, callerName, prefix) in [
            ("AtomicInt", "ints", "__kk_atomic_int"),
            ("AtomicLong", "longs", "__kk_atomic_long"),
            ("AtomicReference", "refs", "__kk_atomic_ref"),
        ] {
            let ownerFQName = ["kotlin", "concurrent", ownerName].map(ctx.interner.intern)
            let owner = try #require(symbols.lookupNominal(fqName: ownerFQName))
            let properties = symbols.lookupAll(fqName: ownerFQName + [ctx.interner.intern("value")])
                .filter { symbols.symbol($0)?.kind == .property }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            let info = try #require(symbols.symbol(property))
            #expect(symbols.parentSymbol(for: property) == owner)
            #expect(info.flags.contains(.mutable))
            #expect(symbols.isSourceBackedSymbol(property) == (mode != .none))
            let caller = try findKIRFunction(named: callerName, in: module, interner: ctx.interner)

            if mode == .source {
                #expect(!info.flags.contains(.synthetic))
                #expect(symbols.externalLinkName(for: property) == nil)
                for (accessor, link) in [
                    (SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property), "\(prefix)_load"),
                    (SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property), "\(prefix)_store"),
                ] {
                    let body = try #require(module.arena.function(for: accessor)).body
                    #expect(caller.body.contains { instruction in
                        guard case let .call(target, _, _, _, _, _, _, _) = instruction else { return false }
                        return target == accessor
                    }, "\(ownerName).value must call its Kotlin accessor")
                    #expect(body.contains { instruction in
                        guard case let .call(target, callee, _, _, _, _, _, _) = instruction else { return false }
                        return ctx.interner.resolve(callee) == link
                            || target.flatMap(symbols.externalLinkName(for:)) == link
                    }, "\(ownerName).value accessor must call \(link)")
                }
            } else if mode == .none {
                #expect(symbols.isSyntheticStubSymbol(property))
                #expect(symbols.externalLinkName(for: property) == "\(prefix)_load")
            } else {
                #expect(info.flags.contains(.importedLibrary))
            }
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102"
                    && $0.message.contains("'value'")
                    && $0.message.contains("'kotlin.concurrent.\(ownerName)'")
            })
        }
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func legacyReferenceUsesOrdinaryMembersAndExplicitAliases(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            import kotlin.concurrent.AtomicReference
            import kotlin.concurrent.compareAndExchange as aliasCAX
            import kotlin.concurrent.get as aliasGet
            import kotlin.concurrent.set as aliasSet
            import kotlin.concurrent.getAndSet as aliasSwap
            import kotlin.concurrent.compareAndSet as aliasCAS
            import kotlin.concurrent.getAndUpdate as aliasOld
            import kotlin.concurrent.updateAndGet as aliasNew
            import kotlin.concurrent.fetchAndUpdate as aliasFetch
            import kotlin.concurrent.updateAndFetch as aliasUpdate
            fun <T> probe(ref: AtomicReference<T>, expected: T, next: T) {
                ref.compareAndExchange(expectedValue = expected, newValue = next)
                ref.get()
                ref.set(value = next)
                ref.getAndSet(newValue = next)
                ref.compareAndSet(expectedValue = expected, newValue = next)
                ref.getAndUpdate(transform = { next })
                ref.updateAndGet(transform = { expected })
                ref.fetchAndUpdate(transform = { next })
                ref.updateAndFetch(transform = { expected })
                ref.aliasCAX(expectedValue = expected, newValue = next)
                ref.aliasGet()
                ref.aliasSet(value = next)
                ref.aliasSwap(newValue = next)
                ref.aliasCAS(expectedValue = expected, newValue = next)
                ref.aliasOld(transform = { next })
                ref.aliasNew(transform = { expected })
                ref.aliasFetch(transform = { next })
                ref.aliasUpdate(transform = { expected })
            }
            fun nullable(ref: AtomicReference<Int?>) {
                probe(ref, expected = null, next = 1)
            }
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let package = ["kotlin", "concurrent"].map(ctx.interner.intern)
        let fqName = package + [ctx.interner.intern("AtomicReference")]
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        let names = KnownCompilerNames(interner: ctx.interner)
        #expect(names.atomicScalarFactoryFQNames.contains(fqName))
        #expect(!names.atomicMigrationReceiverFQNames.contains(fqName))
        #expect(names.atomicMigrationReceiverFQNames.contains(
            ["java", "util", "concurrent", "atomic", "AtomicReference"].map(ctx.interner.intern)
        ))
        for (name, alias) in [
            ("compareAndExchange", "aliasCAX"),
            ("get", "aliasGet"),
            ("set", "aliasSet"),
            ("getAndSet", "aliasSwap"),
            ("compareAndSet", "aliasCAS"),
            ("getAndUpdate", "aliasOld"),
            ("updateAndGet", "aliasNew"),
            ("fetchAndUpdate", "aliasFetch"),
            ("updateAndFetch", "aliasUpdate"),
        ] {
            for spelling in [name, alias] {
                let calls = memberCallExprIDs(named: spelling, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                let call = try #require(calls.count == 1 ? calls.first : nil)
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(mode.matchesOrigin(of: chosen, in: ctx))
                if spelling == name {
                    #expect(sema.symbols.parentSymbol(for: chosen) == owner)
                } else {
                    #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(name)])
                }
            }
        }
    }
}
