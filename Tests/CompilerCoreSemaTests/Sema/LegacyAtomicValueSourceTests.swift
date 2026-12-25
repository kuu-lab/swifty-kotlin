@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite
struct LegacyAtomicValueSourceTests {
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
