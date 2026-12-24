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
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import java.util.concurrent.atomic.AtomicReferenceArray
        import kotlin.concurrent.atomics.AtomicArray
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.AtomicLongArray
        fun ints(value: AtomicIntArray): Int = value.size
        fun longs(value: AtomicLongArray): Int = value.size
        fun refs(value: AtomicArray<String?>): Int = value.size
        fun javaRefs(value: AtomicReferenceArray<String>): Int = value.size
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
        for (owner, readerName, rawLink) in [
            ("AtomicIntArray", "ints", "kk_atomic_int_array_size"),
            ("AtomicLongArray", "longs", "kk_atomic_long_array_size"),
            ("AtomicArray", "refs", "kk_atomic_ref_array_size"),
        ] {
            let fqName = ["kotlin", "concurrent", "atomics", owner].map(ctx.interner.intern)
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
                    && $0.message.contains("'kotlin.concurrent.atomics.\(owner)'")
            })
        }

        let javaFQName = ["java", "util", "concurrent", "atomic", "AtomicReferenceArray"].map(ctx.interner.intern)
        let javaOwner = try #require(symbols.lookupNominal(fqName: javaFQName))
        let javaProperties = symbols.lookupAll(fqName: javaFQName + [ctx.interner.intern("size")])
            .filter { symbols.symbol($0)?.kind == .property }
        #expect(javaProperties.count == 1)
        let javaProperty = try #require(javaProperties.first)
        #expect(symbols.parentSymbol(for: javaProperty) == javaOwner)
        #expect(symbols.propertyType(for: javaProperty) == sema.types.intType)
        #expect(symbols.externalLinkName(for: javaProperty) == "kk_atomic_ref_array_size")
        #expect(sema.bindings.identifierSymbols.contains { expression, symbol in
            symbol == javaProperty && isUserSourceExpr(expression, in: ctx)
        })
    }
}
