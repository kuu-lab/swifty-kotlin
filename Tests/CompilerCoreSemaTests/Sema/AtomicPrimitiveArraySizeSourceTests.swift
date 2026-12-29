@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite
struct AtomicPrimitiveArraySizeSourceTests {
    enum StdlibMode: CaseIterable {
        case none
        case source
        case artifact
    }

    @Test(arguments: StdlibMode.allCases)
    func canonicalPrimitiveArraysKeepSizeInEachStdlibMode(mode: StdlibMode) throws {
        if mode == .artifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let source = """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class, kotlin.ExperimentalStdlibApi::class)
        import java.util.concurrent.atomic.AtomicReferenceArray
        import kotlin.concurrent.atomics.AtomicArray
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.AtomicLongArray
        fun ints(value: AtomicIntArray): Int = value.size
        fun longs(value: AtomicLongArray): Int = value.size
        fun refs(value: AtomicArray<String?>): Int = value.size
        fun javaRefs(value: AtomicReferenceArray<String>): Int = value.size
        fun legacyInts(value: kotlin.concurrent.AtomicIntArray): Int = value.size
        fun legacyLongs(value: kotlin.concurrent.AtomicLongArray): Int = value.size
        fun javaInts(value: java.util.concurrent.atomic.AtomicIntegerArray): Int = value.size
        fun javaLongs(value: java.util.concurrent.atomic.AtomicLongArray): Int = value.size
        fun makeInts(): AtomicIntArray = AtomicIntArray(2) { it }
        fun makeLongs(): AtomicLongArray = AtomicLongArray(2) { 1L }
        """
        // Object mode includes bundled getter bodies even though this test
        // stops at KIR; the user-only KIR dump intentionally omits them.
        let ctx = if mode == .source {
            try kirContext(from: source, emit: .object, includeStdlib: true)
        } else {
            try semaContext(
                from: source,
                emit: mode == .artifact ? .executable : .kirDump,
                includeStdlib: mode != .none,
                allowDefaultStdlibLibrary: mode == .artifact
            )
        }
        #expect((ctx.options.stdlibLibraryPath != nil) == (mode == .artifact))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let ast = try #require(ctx.ast)
        for (ownerName, valueType, fallbackKind) in [
            ("AtomicIntArray", sema.types.intType, StdlibSpecialCallKind.atomicIntArrayFactory),
            ("AtomicLongArray", sema.types.longType, StdlibSpecialCallKind.atomicLongArrayFactory),
        ] {
            let name = ctx.interner.intern(ownerName)
            let call = try #require(firstExprID(in: ast) { id, expr in
                guard isUserSourceExpr(id, in: ctx),
                      case let .call(callee, _, args, _) = expr,
                      args.count == 2,
                      case let .nameRef(calleeName, _) = ast.arena.expr(callee)
                else { return false }
                return calleeName == name
            })
            let owner = try #require(symbols.lookupNominal(fqName: ["kotlin", "concurrent", "atomics", ownerName].map(ctx.interner.intern)))
            let result = try #require(sema.bindings.exprType(for: call))
            #expect(result == sema.types.make(.classType(ClassType(
                classSymbol: owner, args: [], nullability: .nonNull
            ))))
            guard case let .call(_, _, args, _) = ast.arena.expr(call) else {
                Issue.record("Expected numeric atomic array factory call")
                return
            }
            #expect(sema.bindings.exprType(for: args[0].expr) == sema.types.intType)
            let initializer = try #require(sema.bindings.exprType(for: args[1].expr))
            if case let .functionType(function) = sema.types.kind(of: initializer) {
                #expect(function.params == [sema.types.intType])
                #expect(function.returnType == valueType)
            } else {
                Issue.record("Expected numeric atomic initializer function")
            }
            if mode == .none {
                #expect(sema.bindings.stdlibSpecialCallKind(for: call) == fallbackKind)
            } else {
                #expect(sema.bindings.stdlibSpecialCallKind(for: call) == nil)
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                #expect(symbols.isSourceBackedSymbol(chosen))
            }
        }

        for (package, owner, readerName, rawLink) in [
            (["kotlin", "concurrent", "atomics"], "AtomicIntArray", "ints", "kk_atomic_int_array_size"),
            (["kotlin", "concurrent", "atomics"], "AtomicLongArray", "longs", "kk_atomic_long_array_size"),
            (["kotlin", "concurrent", "atomics"], "AtomicArray", "refs", "kk_atomic_ref_array_size"),
            (["java", "util", "concurrent", "atomic"], "AtomicReferenceArray", "javaRefs", "kk_atomic_ref_array_size"),
            (["kotlin", "concurrent"], "AtomicIntArray", "legacyInts", "kk_atomic_int_array_size"),
            (["kotlin", "concurrent"], "AtomicLongArray", "legacyLongs", "kk_atomic_long_array_size"),
            (["java", "util", "concurrent", "atomic"], "AtomicIntegerArray", "javaInts", "kk_atomic_int_array_size"),
            (["java", "util", "concurrent", "atomic"], "AtomicLongArray", "javaLongs", "kk_atomic_long_array_size"),
        ] {
            let fqName = (package + [owner]).map(ctx.interner.intern)
            let nominal = try #require(symbols.lookupNominal(fqName: fqName))
            let properties = symbols.lookupAll(fqName: fqName + [ctx.interner.intern("size")])
                .filter { symbols.symbol($0)?.kind == .property }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            let info = try #require(symbols.symbol(property))
            #expect(symbols.parentSymbol(for: property) == nominal)
            #expect(symbols.propertyType(for: property) == sema.types.intType)
            #expect(symbols.isSourceBackedSymbol(property) == (mode != .none))
            if mode == .none {
                #expect(symbols.isSyntheticStubSymbol(property))
                #expect(symbols.externalLinkName(for: property) == rawLink)
            } else if mode == .source {
                #expect(!info.flags.contains(.synthetic))
                #expect(symbols.externalLinkName(for: property) == nil)
                let module = try #require(ctx.kir)
                let getterID = SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                let getter = try #require(module.arena.function(for: getterID))
                let reader = try findKIRFunction(named: readerName, in: module, interner: ctx.interner)
                let callsGetter = reader.body.contains { instruction in
                    guard case let .call(target, _, _, _, _, _, _, _) = instruction else { return false }
                    return target == getterID
                }
                #expect(callsGetter, "\(owner).size must call its Kotlin getter")
                let getterCallsBridge = getter.body.contains { instruction in
                    guard case let .call(target, callee, _, _, _, _, _, _) = instruction else { return false }
                    return ctx.interner.resolve(callee) == rawLink
                        || target.flatMap(symbols.externalLinkName(for:)) == rawLink
                }
                #expect(getterCallsBridge, "\(owner).size getter must call its private ABI bridge")
            } else {
                #expect(info.flags.contains(.importedLibrary))
            }
            #expect(sema.bindings.identifierSymbols.contains { expression, symbol in
                symbol == property && isUserSourceExpr(expression, in: ctx)
            })
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102"
                    && $0.message.contains("'size'")
                    && $0.message.contains("'\((package + [owner]).joined(separator: "."))'")
            })
        }
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func javaReferenceArrayUsesOrdinaryMembersAndExplicitAliases(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            import java.util.concurrent.atomic.AtomicReferenceArray
            import java.util.concurrent.atomic.getAndSet as aliasSwap
            import java.util.concurrent.atomic.compareAndSet as aliasCAS
            import java.util.concurrent.atomic.weakCompareAndSet as aliasWeak
            import java.util.concurrent.atomic.lazySet as aliasLazy
            import java.util.concurrent.atomic.length as aliasLength
            import java.util.concurrent.atomic.getAndUpdate as aliasOldUpdate
            import java.util.concurrent.atomic.updateAndGet as aliasNewUpdate
            import java.util.concurrent.atomic.getAndAccumulate as aliasOldAccumulate
            import java.util.concurrent.atomic.accumulateAndGet as aliasNewAccumulate
            fun <T> probe(a: AtomicReferenceArray<T>, next: T?) {
                a.getAndSet(index = 0, newValue = next)
                a.compareAndSet(index = 0, expect = null, update = next)
                a.weakCompareAndSet(index = 0, expect = next, update = null)
                a.lazySet(index = 0, newValue = null)
                a.length()
                a.getAndUpdate(index = 0, transform = { next })
                a.updateAndGet(index = 0, transform = { null })
                a.getAndAccumulate(index = 0, x = next, accumulator = { _, x -> x })
                a.accumulateAndGet(index = 0, x = null, accumulator = { _, x -> x })
                a.aliasSwap(0, next)
                a.aliasCAS(0, null, next)
                a.aliasWeak(0, next, null)
                a.aliasLazy(0, null)
                a.aliasLength()
                a.aliasOldUpdate(0) { next }
                a.aliasNewUpdate(0) { null }
                a.aliasOldAccumulate(0, next) { _, x -> x }
                a.aliasNewAccumulate(0, null) { _, x -> x }
            }
            fun nullable(a: AtomicReferenceArray<Int?>) {
                probe(a, next = null)
            }
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let package = ["java", "util", "concurrent", "atomic"].map(ctx.interner.intern)
        let fqName = package + [ctx.interner.intern("AtomicReferenceArray")]
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        let names = KnownCompilerNames(interner: ctx.interner)
        #expect(names.atomicScalarFactoryFQNames.contains(fqName))
        #expect(!names.atomicMigrationReceiverFQNames.contains(fqName))
        #expect(names.atomicMigrationReceiverFQNames.contains(package + [ctx.interner.intern("AtomicReference")]))
        for (name, alias) in [
            ("getAndSet", "aliasSwap"),
            ("compareAndSet", "aliasCAS"),
            ("weakCompareAndSet", "aliasWeak"),
            ("lazySet", "aliasLazy"),
            ("length", "aliasLength"),
            ("getAndUpdate", "aliasOldUpdate"),
            ("updateAndGet", "aliasNewUpdate"),
            ("getAndAccumulate", "aliasOldAccumulate"),
            ("accumulateAndGet", "aliasNewAccumulate"),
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
