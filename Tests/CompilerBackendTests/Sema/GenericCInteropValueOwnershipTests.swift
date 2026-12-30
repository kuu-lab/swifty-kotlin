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

    private func verifyRejectedTypeArguments(bundled: Bool, library: String? = nil) throws {
        let path = "/virtual/generic-cinterop-invalid.kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false,
            stdlibLibraryPath: library, allowDefaultStdlibLibrary: false)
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
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.map(\.code) == ["KSWIFTK-SEMA-BOUND", "KSWIFTK-SEMA-BOUND"],
                "Both out-of-bound type arguments must be rejected independently: \(errors)")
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
        // The actual producer's owner bounds must reject explicit invalid
        // constructor type arguments through ordinary imported resolution.
        try verifyRejectedTypeArguments(bundled: false, library: library.path)
        try LoweringPhase().run(consumer)
        try CodegenPhase().run(consumer)
        let llvm = try String(contentsOfFile: try #require(consumer.generatedLLVMIRPath), encoding: .utf8)
        for link in links {
            #expect(llvm.split(separator: "\n").contains {
                $0.contains("call ") && ($0.contains("@\(link)(") || $0.contains("@\"\(link)\"("))
            })
        }
    }

    @Test
    func independentImportedPrimitiveBoundsStayWithTheirOwnConstructors() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var libraries: [String] = []
        var binderEncodings: [String] = []
        for (name, bound) in [("left", "Boolean"), ("right", "Byte")] {
            let path = directory.appendingPathComponent(name + ".kt").path
            let output = directory.appendingPathComponent(name + ".kklib")
            let producer = makeCompilationContext(inputs: [path], moduleName: name, emit: .library,
                outputPath: output.path, includeStdlib: false, allowDefaultStdlibLibrary: false)
            _ = producer.sourceManager.addFile(path: path, contents: Data("""
                package \(name)
                class Bounded<T : \(bound)>(val value: T)
                """.utf8))
            try runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
            let manifest = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: output.appendingPathComponent("manifest.json"))) as? [String: Any])
            let metadata = try #require(manifest["metadata"] as? String)
            let records = MetadataDecoder().decode(try Data(contentsOf: output.appendingPathComponent(metadata)))
            let record = try #require(records.first { $0.fqName == name + ".Bounded" && $0.kind == .class })
            binderEncodings.append(try #require(record.nominalTypeParameters))
            libraries.append(output.path)
        }
        try #require(binderEncodings.count == 2)
        #expect(binderEncodings[0] == binderEncodings[1], "Independent producers must actually reuse the same metadata binder index: \(binderEncodings)")
        let imports = """
            import left.Bounded as L
            import right.Bounded as R
            """
        for order in [libraries, Array(libraries.reversed())] {
            for (invalid, usage) in [(false, """
                fun l(): L<Boolean> = L<Boolean>(true)
                fun r(): R<Byte> = R<Byte>(1)
                fun ls(x: L<*>): L<*> = x
                fun rs(x: R<out Byte>): R<out Byte> = x
                """), (true, """
                fun l() = L<Int>(1)
                fun r() = R<String>("bad")
                """)] {
                let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
                let ctx = makeCompilationContext(inputs: [path], searchPaths: order, includeStdlib: false,
                                                 allowDefaultStdlibLibrary: false)
                _ = ctx.sourceManager.addFile(path: path, contents: Data((imports + "\n" + usage).utf8))
                try runSema(ctx)
                let sema = try #require(ctx.sema)
                var importedBinders: [SymbolID] = []
                for (name, bound) in [("left", sema.types.booleanType), ("right", sema.types.byteType)] {
                    let owner = try #require(sema.symbols.lookupNominal(fqName: [name, "Bounded"].map(ctx.interner.intern)))
                    #expect(sema.types.nominalTypeParameterUpperBounds(for: owner) == [[bound]])
                    let binder = try #require(sema.types.nominalTypeParameterSymbols(for: owner).first)
                    importedBinders.append(binder)
                    let constructors = sema.symbols.lookupAll(fqName: [name, "Bounded", "<init>"].map(ctx.interner.intern)).filter {
                        sema.symbols.symbol($0)?.kind == .constructor && sema.symbols.parentSymbol(for: $0) == owner
                    }
                    try #require(constructors.count == 1)
                    let constructor = try #require(constructors.first)
                    let signature = try #require(sema.symbols.functionSignature(for: constructor))
                    #expect(signature.typeParameterSymbols == [binder])
                    #expect(signature.typeParameterUpperBoundsList == [[bound]])
                    #expect(sema.symbols.typeParameterUpperBounds(for: binder).isEmpty)
                }
                #expect(importedBinders.count == 2 && importedBinders[0] == importedBinders[1])
                let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
                if invalid {
                    #expect(errors.map(\.code) == ["KSWIFTK-SEMA-BOUND", "KSWIFTK-SEMA-BOUND"], "\(order): \(errors)")
                } else {
                    #expect(errors.isEmpty, "\(order): \(errors)")
                }
            }
        }
    }

    private func compileBoundFixture(_ source: String, module: String, directory: URL,
                                     searchPaths: [String] = []) throws -> URL {
        let path = directory.appendingPathComponent(module + ".kt").path
        let artifact = directory.appendingPathComponent(module + ".kklib")
        let ctx = makeCompilationContext(inputs: [path], moduleName: module, emit: .library,
            outputPath: artifact.path, searchPaths: searchPaths, includeStdlib: false, allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        try CodegenPhase().run(ctx)
        return artifact
    }

    @Test
    func nestedImportedConstructorKeepsEnclosingAndOwnBinderPositions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = try compileBoundFixture("""
            package nested
            class Outer<T : Boolean>(val outer: T) {
                inner class Inner<U : Byte>(val inner: U)
            }
            """, module: "NestedBounds", directory: directory)
        for (invalid, usage) in [(false, """
            fun make(outer: Outer<Boolean>): Outer<Boolean>.Inner<Byte> = outer.Inner<Byte>(1)
            """), (true, """
            fun make(outer: Outer<Boolean>) = outer.Inner<String>("bad")
            """)] {
            let path = directory.appendingPathComponent(UUID().uuidString + ".kt").path
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false,
                allowDefaultStdlibLibrary: false)
            _ = ctx.sourceManager.addFile(path: path, contents: Data(("import nested.Outer\n" + usage).utf8))
            try runSema(ctx)
            let sema = try #require(ctx.sema)
            let outer = try #require(sema.symbols.lookupNominal(fqName: ["nested", "Outer"].map(ctx.interner.intern)))
            let inner = try #require(sema.symbols.lookupNominal(fqName: ["nested", "Outer", "Inner"].map(ctx.interner.intern)))
            let outerBinder = try #require(sema.types.nominalTypeParameterSymbols(for: outer).first)
            let innerBinder = try #require(sema.types.nominalTypeParameterSymbols(for: inner).first)
            #expect(sema.types.nominalTypeParameterUpperBounds(for: outer) == [[sema.types.booleanType]])
            #expect(sema.types.nominalTypeParameterUpperBounds(for: inner) == [[sema.types.byteType]])
            #expect(sema.types.allTypeParameterSymbols(for: inner) == [outerBinder, innerBinder])
            let constructors = sema.symbols.lookupAll(fqName: ["nested", "Outer", "Inner", "<init>"].map(ctx.interner.intern)).filter {
                sema.symbols.symbol($0)?.kind == .constructor && sema.symbols.parentSymbol(for: $0) == inner
            }
            try #require(constructors.count == 1)
            let constructor = try #require(constructors.first)
            let signature = try #require(sema.symbols.functionSignature(for: constructor))
            #expect(signature.classTypeParameterCount == 2)
            #expect(signature.typeParameterSymbols == [outerBinder, innerBinder])
            #expect(signature.typeParameterUpperBoundsList.last == [sema.types.byteType])
            #expect(sema.symbols.typeParameterUpperBounds(for: outerBinder).isEmpty)
            #expect(sema.symbols.typeParameterUpperBounds(for: innerBinder).isEmpty)
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            if invalid {
                #expect(errors.map(\.code) == ["KSWIFTK-SEMA-BOUND"], "\(errors)")
            } else {
                #expect(errors.isEmpty, "\(errors)")
                #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == constructor })
            }
        }
    }

    @Test
    func absentExternalOwnerBoundRetainsOrdinaryMetadataRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let dependency = try compileBoundFixture("""
            package external
            open class Base
            """, module: "ExternalBound", directory: directory)
        let library = try compileBoundFixture("""
            package recovery
            import external.Base
            class Bounded<T : Base>
            """, module: "RecoveryBound", directory: directory, searchPaths: [dependency.path])
        let path = directory.appendingPathComponent("Consumer.kt").path
        let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false,
            allowDefaultStdlibLibrary: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data("""
            import recovery.Bounded
            fun recover() = Bounded<String>()
            """.utf8))
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let owner = try #require(sema.symbols.lookupNominal(fqName: ["recovery", "Bounded"].map(ctx.interner.intern)))
        let bounds = try #require(sema.types.nominalTypeParameterUpperBounds(for: owner))
        #expect(bounds == [[sema.types.withNullability(.platformType, for: sema.types.anyType)]])
        let constructors = sema.symbols.lookupAll(fqName: ["recovery", "Bounded", "<init>"].map(ctx.interner.intern)).filter {
            sema.symbols.symbol($0)?.kind == .constructor && sema.symbols.parentSymbol(for: $0) == owner
        }
        try #require(constructors.count == 1)
        let constructor = try #require(constructors.first)
        let signature = try #require(sema.symbols.functionSignature(for: constructor))
        #expect(signature.typeParameterUpperBoundsList == [[]])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0004" })
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == constructor })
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
