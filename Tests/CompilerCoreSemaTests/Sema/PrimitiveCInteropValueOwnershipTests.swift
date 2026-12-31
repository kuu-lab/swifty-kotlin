@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct PrimitiveCInteropValueOwnershipTests {
    private static let valueTypes = ["Short", "Int", "Long", "UByte", "UShort", "UInt", "ULong", "Float", "Double"]

    @Test(arguments: [false, true])
    func primitiveValuePropertyUsesOrdinarySourceAccessorsWhenAvailable(bundled: Bool) throws {
        let path = "/virtual/primitive-cinterop-values.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.NativePtr
            \(Self.valueTypes.map { "import kotlinx.cinterop.\($0)Var" }.joined(separator: "\n"))
            \(Self.valueTypes.map { name in
                """
                fun copy\(name)(p: \(name)Var, v: \(name)): \(name) {
                    p.value = v
                    val ptr: CPointer<\(name)Var> = p.ptr
                    val raw: NativePtr = p.rawPtr
                    return p.value
                }
                """
            }.joined(separator: "\n"))
            """.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            for suffix in ["/internal/Annotations.kt", "/cinterop/SignedPrimitiveVars.kt", "/cinterop/PrimitiveVars.kt"] {
                let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
                _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
        }
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let module = try #require(ctx.kir)
        for (name, expectedType, link) in [
            ("ShortVar", sema.types.shortType, "kk_cvar_short_load"),
            ("IntVar", sema.types.intType, "kk_cvar_int_load"),
            ("LongVar", sema.types.longType, "kk_cvar_long_load"),
            ("UByteVar", sema.types.ubyteType, "kk_cvar_ubyte_load"),
            ("UShortVar", sema.types.ushortType, "kk_cvar_ushort_load"),
            ("UIntVar", sema.types.uintType, "kk_cvar_uint_load"),
            ("ULongVar", sema.types.ulongType, "kk_cvar_ulong_load"),
            ("FloatVar", sema.types.floatType, "kk_cvar_float_load"),
            ("DoubleVar", sema.types.doubleType, "kk_cvar_double_load"),
        ] {
            let ownerFQName = ["kotlinx", "cinterop", name].map(ctx.interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
            // CInterop still retains the nominal compiler handle anchor.
            // The authored class must bind to that exact anchor, not create a
            // duplicate class symbol.
            #expect(sema.bindings.declSymbols.contains { declaration, symbol in
                guard symbol == owner, case .classDecl? = ast.arena.decl(declaration) else { return false }
                return true
            } == bundled)
            let properties = sema.symbols.lookupAll(fqName: ownerFQName + [ctx.interner.intern("value")]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            #expect(sema.symbols.parentSymbol(for: property) == owner)
            #expect(sema.symbols.propertyType(for: property) == expectedType)
            #expect(sema.symbols.symbol(property)?.flags.contains(.mutable) == true)
            #expect(sema.symbols.isSourceBackedSymbol(property) == bundled)
            if bundled {
                #expect(sema.symbols.externalLinkName(for: property)?.isEmpty != false)
                let getter = sema.symbols.extensionPropertyGetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                let setter = sema.symbols.extensionPropertySetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
                for (accessor, abi) in [(getter, link), (setter, link.replacingOccurrences(of: "_load", with: "_store"))] {
                    let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == accessor })
                    #expect(function.body.contains { instruction in
                        guard case let .call(_, callee, _, _, canThrow, _, _, _) = instruction else { return false }
                        return ctx.interner.resolve(callee) == abi && !canThrow
                    })
                }
            } else {
                #expect(sema.symbols.externalLinkName(for: property) == link)
            }
        }
    }
}

@Suite
struct SignedCInteropValueOwnershipTests {
    @Test(arguments: [false, true])
    func signedValuePropertyUsesOrdinarySourceAccessorsWhenAvailable(bundled: Bool) throws {
        let path = "/virtual/signed-cinterop-values.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.ShortVar
            import kotlinx.cinterop.IntVar
            import kotlinx.cinterop.LongVar
            import kotlinx.cinterop.CPointer
            import kotlinx.cinterop.NativePtr
            fun shortReadWrite(value: ShortVar, input: Short): Short {
                value.value = input
                val ptr: CPointer<ShortVar> = value.ptr
                val raw: NativePtr = value.rawPtr
                return value.value
            }
            fun intReadWrite(value: IntVar, input: Int): Int {
                value.value = input
                val ptr: CPointer<IntVar> = value.ptr
                return value.value
            }
            fun longReadWrite(value: LongVar, input: Long): Long {
                value.value = input
                val ptr: CPointer<LongVar> = value.ptr
                return value.value
            }
            """.utf8))
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            for suffix in ["/internal/Annotations.kt", "/cinterop/SignedPrimitiveVars.kt"] {
                let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
                _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
        }
        try runToKIR(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let module = try #require(ctx.kir)
        for (name, expectedType, link) in [
            ("ShortVar", sema.types.shortType, "kk_cvar_short_load"),
            ("IntVar", sema.types.intType, "kk_cvar_int_load"),
            ("LongVar", sema.types.longType, "kk_cvar_long_load"),
        ] {
            let ownerFQName = ["kotlinx", "cinterop", name].map(ctx.interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: ownerFQName))
            // CInterop still retains the nominal compiler handle anchor.
            // The authored class must bind to that exact anchor, not create a
            // duplicate class symbol.
            #expect(sema.bindings.declSymbols.contains { declaration, symbol in
                guard symbol == owner, case .classDecl? = ast.arena.decl(declaration) else { return false }
                return true
            } == bundled)
            let properties = sema.symbols.lookupAll(fqName: ownerFQName + [ctx.interner.intern("value")]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            #expect(sema.symbols.parentSymbol(for: property) == owner)
            #expect(sema.symbols.propertyType(for: property) == expectedType)
            #expect(sema.symbols.symbol(property)?.flags.contains(.mutable) == true)
            #expect(sema.symbols.isSourceBackedSymbol(property) == bundled)
            if bundled {
                #expect(sema.symbols.externalLinkName(for: property)?.isEmpty != false)
                let getter = sema.symbols.extensionPropertyGetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                let setter = sema.symbols.extensionPropertySetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
                for (accessor, abi) in [(getter, link), (setter, link.replacingOccurrences(of: "_load", with: "_store"))] {
                    let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == accessor })
                    #expect(function.body.contains { instruction in
                        guard case let .call(_, callee, _, _, canThrow, _, _, _) = instruction else { return false }
                        return ctx.interner.resolve(callee) == abi && !canThrow
                    })
                }
            } else {
                #expect(sema.symbols.externalLinkName(for: property) == link)
            }
        }
    }
}
