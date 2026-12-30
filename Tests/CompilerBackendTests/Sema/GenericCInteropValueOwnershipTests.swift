@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct GenericCInteropValueOwnershipTests {
    private static let usage = """
        @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
        import kotlinx.cinterop.BooleanVar
        import kotlinx.cinterop.BooleanVarOf
        import kotlinx.cinterop.ByteVar
        import kotlinx.cinterop.ByteVarOf
        import kotlinx.cinterop.CPointer
        import kotlinx.cinterop.NativePtr

        fun boolAlias(p: BooleanVar, x: Boolean): Boolean {
            p.value = x
            val ptr: CPointer<BooleanVarOf<Boolean>> = p.ptr
            val raw: NativePtr = p.rawPtr
            return p.value
        }
        fun byteAlias(p: ByteVar, x: Byte): Byte {
            p.value = x
            val ptr: CPointer<ByteVarOf<Byte>> = p.ptr
            val raw: NativePtr = p.rawPtr
            return p.value
        }
        fun <T : Boolean> boolGeneric(p: BooleanVarOf<T>, x: Boolean): Boolean {
            p.value = x
            val ptr: CPointer<BooleanVarOf<T>> = p.ptr
            return p.value
        }
        fun <T : Byte> byteGeneric(p: ByteVarOf<T>, x: Byte): Byte {
            p.value = x
            val ptr: CPointer<ByteVarOf<T>> = p.ptr
            return p.value
        }
        fun boolRaw(raw: NativePtr): BooleanVarOf<Boolean> = BooleanVarOf<Boolean>(raw)
        fun byteRaw(raw: NativePtr): ByteVarOf<Byte> = ByteVarOf<Byte>(raw)
        """

    private func addFixture(to ctx: CompilationContext) throws {
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for suffix in ["/internal/Annotations.kt", "/cinterop/GenericPrimitiveVars.kt"] {
            let source = try #require(sources.first { $0.path.hasSuffix(suffix) })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
    }

    private func verifyRejectedTypeArguments(bundled: Bool) throws {
        let path = "/virtual/generic-cinterop-invalid.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        if bundled { try addFixture(to: ctx) }
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            @file:OptIn(kotlinx.cinterop.ExperimentalForeignApi::class)
            import kotlinx.cinterop.BooleanVarOf
            import kotlinx.cinterop.ByteVarOf
            import kotlinx.cinterop.NativePtr
            fun invalidBool(raw: NativePtr) = BooleanVarOf<Int>(raw)
            fun invalidByte(raw: NativePtr) = ByteVarOf<String>(raw)
            """.utf8))
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.filter { $0.severity == .error }.count >= 2, "Both out-of-bound type arguments must be rejected")
    }

    @Test(arguments: [false, true])
    func bareAndSourceGenericValueAccessors(bundled: Bool) throws {
        let path = "/virtual/generic-cinterop-values.kt"
        let ctx = makeCompilationContext(inputs: [path], emit: .object, includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        if bundled { try addFixture(to: ctx) }
        try runToKIR(ctx)
        _ = try verify(ctx, source: bundled, imported: false)
        try verifyRejectedTypeArguments(bundled: bundled)
    }

    @Test
    func partialArtifactPreservesGenericValueAccessors() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("GenericValues.kklib")
        let producer = makeCompilationContext(inputs: [], moduleName: "GenericValues", emit: .library, outputPath: library.path, includeStdlib: false, stdlibOnly: true)
        try addFixture(to: producer)
        try runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        let path = "/virtual/generic-cinterop-consumer.kt"
        let consumer = makeCompilationContext(inputs: [path], emit: .llvmIR, outputPath: directory.appendingPathComponent("Consumer.ll").path, includeStdlib: false, stdlibLibraryPath: library.path)
        _ = consumer.sourceManager.addFile(path: path, contents: Data(Self.usage.utf8))
        try runToKIR(consumer)
        let links = try verify(consumer, source: false, imported: true)
        // Imported owner bounds are validated by the positive assertions below;
        // rejecting invalid imported constructor arguments is tracked separately in #27176.
        try LoweringPhase().run(consumer)
        try CodegenPhase().run(consumer)
        let llvm = try String(contentsOfFile: try #require(consumer.generatedLLVMIRPath), encoding: .utf8)
        for link in links {
            #expect(llvm.split(separator: "\n").contains {
                $0.contains("call ") && ($0.contains("@\(link)(") || $0.contains("@\"\(link)\"("))
            })
        }
    }

    private func verify(_ ctx: CompilationContext, source: Bool, imported: Bool) throws -> [String] {
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let module = try #require(ctx.kir)
        let interner = ctx.interner
        let nativePtr = try #require(ctx.symbol("kotlinx.cinterop.NativePtr"))
        let nativePtrType = sema.types.make(.classType(ClassType(classSymbol: nativePtr, args: [], nullability: .nonNull)))
        var links: [String] = []
        for (name, bound, prefix, usagePrefix) in [
            ("BooleanVarOf", sema.types.booleanType, "kk_cvar_bool", "bool"),
            ("ByteVarOf", sema.types.byteType, "kk_cvar_byte", "byte"),
        ] {
            let fqName = ["kotlinx", "cinterop", name].map(interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
            let parameters = sema.types.nominalTypeParameterSymbols(for: owner)
            #expect(parameters.count == 1)
            let parameter = try #require(parameters.first)
            if imported {
                // Imported metadata stores nominal bounds on the owner,
                // rather than on producer-local type-parameter IDs.
                #expect(sema.types.nominalTypeParameterUpperBounds(for: owner) == [[bound]])
            } else {
                #expect(sema.symbols.typeParameterUpperBounds(for: parameter) == [bound])
            }
            let parameterType = sema.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
            let expectedOwnerType = sema.types.make(.classType(ClassType(classSymbol: owner, args: [.invariant(parameterType)], nullability: .nonNull)))
            let constructors = sema.symbols.lookupAll(fqName: fqName + [interner.intern("<init>")]).filter {
                sema.symbols.symbol($0)?.kind == .constructor && sema.symbols.symbol($0)?.visibility == .public
            }
            #expect(constructors.count == 1)
            let constructor = try #require(constructors.first)
            let signature = try #require(sema.symbols.functionSignature(for: constructor))
            #expect(signature.parameterTypes == [nativePtrType])
            #expect(signature.returnType == expectedOwnerType)
            let properties = sema.symbols.lookupAll(fqName: fqName + [interner.intern("value")]).filter { sema.symbols.symbol($0)?.kind == .property }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            #expect(sema.symbols.parentSymbol(for: property) == owner)
            #expect(sema.symbols.propertyType(for: property) == bound)
            #expect(sema.symbols.symbol(property)?.flags.contains(.mutable) == true)
            #expect(sema.symbols.isSourceBackedSymbol(property) == (source || imported))
            #expect(sema.symbols.isImportedStdlibSymbol(property) == imported)
            if source || imported {
                #expect(sema.symbols.externalLinkName(for: property)?.isEmpty != false)
                let getter = sema.symbols.extensionPropertyGetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)
                let setter = sema.symbols.extensionPropertySetterAccessor(for: property)
                    ?? SyntheticSymbolScheme.propertySetterAccessorSymbol(for: property)
                for (accessor, suffix, argumentCount) in [(getter, "_load", 1), (setter, "_store", 2)] {
                    if source {
                        let function = try #require(findAllKIRFunctions(in: module).first { $0.symbol == accessor })
                        #expect(function.body.contains { instruction in
                            guard case let .call(_, callee, args, _, canThrow, _, _, _) = instruction else { return false }
                            return interner.resolve(callee) == prefix + suffix && args.count == argumentCount && !canThrow
                        })
                    } else {
                        links.append(try #require(sema.symbols.externalLinkName(for: accessor)))
                        for route in ["Alias", "Generic"] {
                            let user = try #require(findAllKIRFunctions(in: module).first { interner.resolve($0.name) == usagePrefix + route })
                            #expect(user.body.contains { instruction in
                                guard case let .call(symbol, _, args, _, _, _, _, _) = instruction else { return false }
                                return symbol == accessor && args.count == argumentCount
                            })
                        }
                    }
                }
            } else {
                #expect(sema.symbols.externalLinkName(for: property) == prefix + "_load")
            }
        }
        return links
    }
}
