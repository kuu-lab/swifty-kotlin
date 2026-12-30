#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
import TestStdlibCache
@testable import CompilerTestSupport

@Suite
struct LibMetadataSerializationTests {
    @Test(arguments: [SymbolKind.function, .property])
    func memberExtensionFlagSurvivesMetadataRoundTrip(kind: SymbolKind) throws {
        let record = MetadataRecord(
            kind: kind, fqName: "demo.C.sum", isMemberExtension: true,
            receiverOwnerFQName: "demo.C", typeSignature: "F1<Ldemo.C;,I>"
        )
        let encoder = MetadataEncoder()
        for serialized in [Data(encoder.serialize([record]).utf8), encoder.serializeCompactIndexed([record])] {
            let decoded = MetadataDecoder().decode(serialized)
            #expect(try #require(decoded.first).isMemberExtension)
        }
        let file = try #require(IndexedMetadataFile(data: encoder.serializeCompactIndexed([record])))
        let entry = try #require(file.entries.first)
        #expect(try #require(file.record(for: entry)).isMemberExtension)
    }

    @Test func testImportedCompletionHandlerKeepsNonLocalReturnMask() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: [
            """
            import kotlinx.coroutines.*
            fun register(job: Job) {
                job.invokeOnCompletion { println(it) }
                job.invokeOnCompletion(true, false) { println(it) }
            }
            """,
        ],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let names = KnownCompilerNames(interner: ctx.interner)
        let completionFQName = Array(names.kotlinxCoroutinesJobFQName.dropLast()) + [ctx.interner.intern("invokeOnCompletion")]
        let functions = sema.symbols.lookupAll(fqName: completionFQName)
            .compactMap { sema.symbols.symbol($0) }
        #expect(functions.count == 2)
        for function in functions {
            let signature = try #require(sema.symbols.functionSignature(for: function.id))
            #expect(signature.valueParameterAllowsNonLocalReturn == Array(repeating: false, count: signature.parameterTypes.count))
        }
    }

    @Test
    func importedNominalNonNullBoundsAreChecked() throws {
        let producer = try semaContext(from: [
            """
            package bounds
            import external.Marker
            interface RequiresAny<T : Any>
            interface AllowsNull<T : Any?>
            interface RequiresMarker<T : Marker>
            typealias BoundAlias<T> = RequiresAny<T>
            """,
            "package external; interface Marker"
        ], includeStdlib: false)
        let sema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "Bounds",
            interner: producer.interner, functionLinkNames: [:], includeSynthetic: false
        )
        let library = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: library) }
        try """
        { "formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "Bounds", "metadata": "metadata.bin" }
        """.write(to: library.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        func writeMetadata(_ records: [MetadataRecord]) throws {
            let metadata = encoder.serializeCompactIndexed(records)
            try metadata.write(to: library.appendingPathComponent("metadata.bin"), options: .atomic)
        }
        try writeMetadata(records)

        let valid = """
        import bounds.*
        import external.Marker
        fun <T : Marker> genuineNominalBound(value: RequiresMarker<T>) {}
        fun <T : Any> bounded(value: RequiresAny<T>) {}
        fun <T> dnn(value: BoundAlias<T & Any>) {}
        fun <T> nullable(value: AllowsNull<T>) {}
        fun star(value: RequiresAny<*>) {}
        """
        try withTemporaryFile(contents: valid) { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        }

        let invalid = """
        import bounds.*
        fun <T> unbounded(value: RequiresAny<T>) {}
        fun <T : Any?> nullableBound(value: BoundAlias<T>) {}
        fun nullableConcrete(value: RequiresAny<String?>) {}
        """
        try withTemporaryFile(contents: invalid) { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-BOUND").count == 3)
        }
        // Recover a genuinely missing dependency permissively; its decoded
        // fallback is not the explicitly encoded non-null bound on RequiresAny.
        try writeMetadata(records.filter { $0.fqName != "external" && !$0.fqName.hasPrefix("external.") })
        let missingDependency = """
        import bounds.RequiresMarker
        fun missing(value: RequiresMarker<String?>) {}
        """
        try withTemporaryFile(contents: missingDependency) { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [library.path], includeStdlib: false)
            try runSema(ctx)
            #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            #expect(ctx.diagnosticsWithCode("KSWIFTK-LIB-0004").count == 1)
        }
    }

    @Test func testIndexedMetadataRoundTripUsesByteOffsets() throws {
        let records = [
            MetadataRecord(
                kind: .function,
                mangledName: "_kk_first",
                fqName: "demo.first",
                arity: 1,
                receiverOwnerFQName: "demo.Receiver",
                typeSignature: "F1<I,I>",
                externalLinkName: "_kk_first"
            ),
            MetadataRecord(
                kind: .property,
                mangledName: "_kk_日本語",
                fqName: "demo.日本語",
                typeSignature: "I"
            ),
            MetadataRecord(
                kind: .class,
                mangledName: "_kk_owner",
                fqName: "demo.Owner",
                companionObjectFQName: "demo.Owner.Companion"
            ),
        ]

        let encoder = MetadataEncoder()
        let serialized = encoder.serializeCompactIndexed(records)
        #expect(serialized.starts(with: CompactMetadataIndex.magic))
        let file = try #require(IndexedMetadataFile(data: serialized))
        #expect(file.entries.count == records.count)
        let lengths = encoder.serialize(records).split(separator: "\n").dropFirst().map { $0.utf8.count + 1 }
        try #require(lengths.count == 3)
        #expect(file.entries.map(\.length) == lengths)
        #expect(file.entries.map(\.offset) == [0, lengths[0], lengths[0] + lengths[1]])
        #expect(file.entries[0].record.receiverOwnerFQName == "demo.Receiver")
        #expect(file.entries[2].record.companionObjectFQName == "demo.Owner.Companion")
        #expect(file.entries.compactMap { file.record(for: $0).map(\.fqName) } == records.map(\.fqName))
        let decoded = MetadataDecoder().decode(serialized)
        #expect(decoded.map(\.fqName) == records.map(\.fqName))
        #expect(decoded[0].receiverOwnerFQName == "demo.Receiver")
        #expect(decoded[2].companionObjectFQName == "demo.Owner.Companion")
    }

    @Test
    func testIndexedLibraryImportDefersBodyUntilSignatureQuery() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        try """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "LazyMetadata",
          "metadata": "metadata.bin"
        }
        """.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)

        let records = [
            MetadataRecord(kind: .package, mangledName: "_", fqName: "lazy"),
            MetadataRecord(
                kind: .function,
                mangledName: "_kk_used",
                fqName: "lazy.used",
                arity: 1,
                receiverOwnerFQName: "lazy.Receiver",
                typeSignature: "F1<I,I>"
            ),
            MetadataRecord(kind: .function, mangledName: "_kk_unused", fqName: "lazy.unused", arity: 1, typeSignature: "F1<I,I>"),
        ]
        let encoder = MetadataEncoder()
        let metadata = encoder.serializeCompactIndexed(records)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"))

        let ctx = makeCompilationContext(
            inputs: [],
            moduleName: "LazyConsumer",
            emit: .kirDump,
            searchPaths: [libDir.path],
            includeStdlib: true
        )
        let symbols = SymbolTable()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let importedInlineFunctions = ImportedInlineFunctionStore()
        let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: ctx.options,
            symbols: symbols,
            types: types,
            diagnostics: diagnostics,
            interner: ctx.interner,
            importedInlineFunctions: importedInlineFunctions
        )

        let usedSymbol = try #require(symbols.lookup(fqName: ["lazy", "used"].map(ctx.interner.intern)))
        let unusedSymbol = try #require(symbols.lookup(fqName: ["lazy", "unused"].map(ctx.interner.intern)))
        let used = try #require(work.importedBindings.first { $0.symbol == usedSymbol })
        let unused = try #require(work.importedBindings.first { $0.symbol == unusedSymbol })
        let package = try #require(work.importedBindings.first { $0.record.kind == .package })
        #expect(work.lazyLoaderState != nil)
        #expect(!used.isMaterialized)
        #expect(!unused.isMaterialized)
        #expect(used.record.receiverOwnerFQName == ["lazy", "Receiver"].map(ctx.interner.intern))
        #expect(symbols.parentSymbol(for: used.symbol) == package.symbol)
        #expect(symbols.functionSignature(for: used.symbol)?.parameterTypes.count == 1)
        #expect(used.isMaterialized)
        #expect(!unused.isMaterialized)
        #expect(symbols.parentSymbol(for: unused.symbol) == nil)
        #expect(!diagnostics.hasError)
    }

    @Test func testCompactImportRegistersMachineryShellsOnDemand() throws {
        let libDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: libDir) }
        try """
        {"formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "CompactShells", "metadata": "metadata.bin"}
        """.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)

        let records = [
            MetadataRecord(
                kind: .function,
                mangledName: "_kk_echo",
                fqName: "compact.echo",
                arity: 1,
                typeSignature: "F1<I,I>",
                valueParameterNames: ["value"]
            ),
            MetadataRecord(kind: .valueParameter, fqName: "compact.echo.value", typeSignature: "I"),
            MetadataRecord(kind: .local, fqName: "compact.echo.$local.0", typeSignature: "I"),
            MetadataRecord(
                kind: .property,
                fqName: "compact.value",
                typeSignature: "I",
                propertyGetterExternalLinkName: "_kk_compact_value_get"
            ),
            MetadataRecord(
                kind: .function,
                mangledName: "_kk_phantom",
                fqName: "compact.phantom",
                typeSignature: "F0<Z>"
            ),
            MetadataRecord(kind: .typeParameter, fqName: "compact.phantom.$1.T"),
            MetadataRecord(
                kind: .function,
                mangledName: "_kk_modern",
                fqName: "compact.modern",
                arity: 1,
                typeSignature: "F1<T10,T10>",
                callableTypeParameterSignatures: ["T10"]
            ),
            MetadataRecord(kind: .typeParameter, fqName: "compact.modern.$2.U"),
        ]
        try MetadataEncoder().serializeCompactIndexed(records)
            .write(to: libDir.appendingPathComponent("metadata.bin"))

        let ctx = makeCompilationContext(
            inputs: [], moduleName: "CompactShellConsumer", emit: .kirDump,
            searchPaths: [libDir.path], includeStdlib: false
        )
        let symbols = SymbolTable()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: ctx.options,
            symbols: symbols,
            types: types,
            diagnostics: diagnostics,
            interner: ctx.interner,
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let function = try #require(symbols.lookup(fqName: ["compact", "echo"].map(ctx.interner.intern)))
        let parameterFQName = ["compact", "echo", "value"].map(ctx.interner.intern)
        let propertyFQName = ["compact", "value"].map(ctx.interner.intern)
        let getterFQName = ["compact", "value", "$get"].map(ctx.interner.intern)
        let phantomFQName = ["compact", "phantom"].map(ctx.interner.intern)
        let phantomParameterFQName = ["compact", "phantom", "$1", "T"].map(ctx.interner.intern)
        let modernFQName = ["compact", "modern"].map(ctx.interner.intern)

        func isMachineryBinding(_ binding: DataFlowSemaPhase.ImportedLibraryBinding) -> Bool {
            binding.record.kind == .valueParameter || binding.record.kind == .local || binding.record.kind == .typeParameter
        }
        // Nothing has been looked up yet, so no machinery record may have been bound.
        #expect(!work.importedBindings.contains(where: isMachineryBinding))

        let property = try #require(symbols.lookup(fqName: propertyFQName))
        let propertyBinding = try #require(work.importedBindings.first { $0.symbol == property })
        #expect(!propertyBinding.isMaterialized)

        let signature = try #require(symbols.functionSignature(for: function))
        #expect(signature.valueParameterSymbols.count == 1)
        #expect(symbols.lookup(fqName: parameterFQName) == signature.valueParameterSymbols.first)

        symbols.ensureLazyImportedMetadataLoaded(for: property)
        let getter = try #require(symbols.lookup(fqName: getterFQName))
        #expect(symbols.externalLinkName(for: getter) == "_kk_compact_value_get")
        #expect(try #require(symbols.functionSignature(for: getter)).parameterTypes.isEmpty)
        #expect(propertyBinding.isMaterialized)

        let phantom = try #require(symbols.lookup(fqName: phantomFQName))
        let phantomSignature = try #require(symbols.functionSignature(for: phantom))
        #expect(phantomSignature.typeParameterSymbols.count == 1)
        #expect(symbols.lookup(fqName: phantomParameterFQName) == phantomSignature.typeParameterSymbols.first)
        let modern = try #require(symbols.lookup(fqName: modernFQName))
        let modernSignature = try #require(symbols.functionSignature(for: modern))
        #expect(modernSignature.typeParameterSymbols.count == 1)
        #expect(!diagnostics.hasError)
    }

    @Test func testLazyImportedMetadataLoaderRunsOncePerSymbol() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let interner = StringInterner()
        let name = interner.intern("Imported")
        let symbol = symbols.define(
            kind: .class,
            name: name,
            fqName: [name],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary]
        )
        let typeName = interner.intern("ImportedType")
        let typeSymbol = symbols.define(
            kind: .class,
            name: typeName,
            fqName: [typeName],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary]
        )
        let functionName = interner.intern("importedFunction")
        let functionSymbol = symbols.define(
            kind: .function,
            name: functionName,
            fqName: [functionName],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary]
        )
        var loadCount = 0
        symbols.setLazyImportedMetadataLoader { loadedSymbol in
            #expect(loadedSymbol == symbol || loadedSymbol == typeSymbol || loadedSymbol == functionSymbol)
            loadCount += 1
        }

        #expect(symbols.lookupByShortName(functionName) == [functionSymbol])
        #expect(loadCount == 0)
        _ = symbols.functionSignature(for: functionSymbol)
        _ = symbols.functionSignature(for: functionSymbol)
        _ = symbols.directSupertypes(for: symbol)
        _ = symbols.directSupertypes(for: symbol)
        _ = types.directNominalSupertypes(for: typeSymbol)
        _ = types.directNominalSupertypes(for: typeSymbol)

        #expect(loadCount == 3)
    }

    @Test func testIndexedStdlibNominalGenericsSurviveSyntheticRegistration() throws {
        TestStdlibCache.shared.prepare()
        let stdlibPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = makeCompilationContext(
            inputs: [],
            moduleName: "LazyGenericConsumer",
            includeStdlib: true,
            stdlibLibraryPath: stdlibPath
        )
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let diagnostics = DiagnosticEngine()
        let importedInlineFunctions = ImportedInlineFunctionStore()
        let phase = DataFlowSemaPhase()
        _ = phase.loadImportedLibrarySymbols(
            options: ctx.options,
            symbols: symbols,
            types: types,
            diagnostics: diagnostics,
            interner: ctx.interner,
            importedInlineFunctions: importedInlineFunctions
        )
        phase.registerSyntheticCollectionStubs(
            symbols: symbols,
            types: types,
            interner: ctx.interner,
            bundledIndex: .empty
        )
        let listSymbol = try #require(symbols.lookup(fqName: ["kotlin", "collections", "List"].map(ctx.interner.intern)))
        let iterableSymbol = try #require(symbols.lookup(fqName: ["kotlin", "collections", "Iterable"].map(ctx.interner.intern)))

        let lifted = try #require(types.liftedNominalSupertypeArgs(
            from: listSymbol,
            childArgs: [.out(types.stringType)],
            to: iterableSymbol
        ))

        let liftedType: TypeID? = switch try #require(lifted.first) {
        case let .invariant(type), let .in(type), let .out(type): type
        case .star: nil
        }
        #expect(liftedType == types.stringType)
        let unresolvedLayoutWarnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0004" }
        #expect(
            unresolvedLayoutWarnings.isEmpty,
            "Indexed stdlib layout entries must resolve during recursive lazy materialization: \(unresolvedLayoutWarnings.map(\.message))"
        )
        #expect(!diagnostics.hasError)
    }

    @Test func testIndexedStdlibCompanionPropertyMaterializesFromShell() throws {
        TestStdlibCache.shared.prepare()
        let stdlibPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        let ctx = makeCompilationContext(
            inputs: [],
            moduleName: "LazyCompanionConsumer",
            includeStdlib: true,
            stdlibLibraryPath: stdlibPath
        )
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let diagnostics = DiagnosticEngine()
        let importedInlineFunctions = ImportedInlineFunctionStore()
        _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: ctx.options,
            symbols: symbols,
            types: types,
            diagnostics: diagnostics,
            interner: ctx.interner,
            importedInlineFunctions: importedInlineFunctions
        )

        let ownerFQName = ["kotlin", "KotlinVersion"].map(ctx.interner.intern)
        let companionFQName = ownerFQName + [ctx.interner.intern("Companion")]
        let currentFQName = companionFQName + [ctx.interner.intern("CURRENT")]
        let owner = try #require(symbols.lookup(fqName: ownerFQName))
        let companion = try #require(symbols.lookup(fqName: companionFQName))
        let current = try #require(symbols.lookup(fqName: currentFQName))

        #expect(symbols.companionObjectSymbol(for: owner) == companion)
        #expect(symbols.parentSymbol(for: companion) == owner)
        #expect(symbols.parentSymbol(for: current) == companion)
        #expect(symbols.propertyType(for: current) != nil)
        #expect(!diagnostics.hasError)
    }

    // MARK: - MetadataSerializer Round-Trip Tests

    @Test func testMetadataEncoderDecoderRoundTripForFunctionRecord() {
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_kk_ext_id",
            fqName: "ext.id",
            arity: 1,
            isSuspend: false,
            isInline: true,
            typeSignature: "F1<I,I>",
            valueParameterAllowsNonLocalReturn: [false],
            externalLinkName: "_ext_id"
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)

        #expect(decoded.count == 1)
        let r = decoded[0]
        #expect(r.kind == .function)
        #expect(r.mangledName == "_kk_ext_id")
        #expect(r.fqName == "ext.id")
        #expect(r.arity == 1)
        #expect(r.isSuspend == false)
        #expect(r.isInline == true)
        #expect(r.typeSignature == "F1<I,I>")
        #expect(r.valueParameterAllowsNonLocalReturn == [false])
        #expect(r.externalLinkName == "_ext_id")
    }

    /// An override that inherits its base's default arguments serializes the
    /// *effective* defaults mask together with the base stub's link: imported
    /// overrides are excluded from the consumer's defaults-inheritance scan,
    /// so the record must be self-describing for `obj.f()` to resolve and
    /// route through the base's emitted `$default` stub.
    @Test func inheritedDefaultArgumentsSerializeEffectiveMaskAndBaseStubLink() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        func define(_ name: String, kind: SymbolKind, flags: SymbolFlags = []) -> SymbolID {
            let fqName = name.split(separator: ".").map { interner.intern(String($0)) }
            return symbols.define(kind: kind, name: fqName.last!, fqName: fqName, declSite: nil, visibility: .public, flags: flags)
        }
        let aClass = define("A", kind: .interface)
        let bClass = define("B", kind: .class)
        let aFn = define("A.f", kind: .function)
        let bFn = define("B.f", kind: .function, flags: [.overrideMember])
        symbols.setParentSymbol(aClass, for: aFn)
        symbols.setParentSymbol(bClass, for: bFn)
        symbols.setDirectSupertypes([aClass], for: bClass)
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [types.intType], returnType: types.unitType, valueParameterHasDefaultValues: [true]),
            for: aFn
        )
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [types.intType], returnType: types.unitType, valueParameterHasDefaultValues: [false]),
            for: bFn
        )
        symbols.setExternalLinkName(
            "kk_fn_A_f_default",
            for: SyntheticSymbolScheme.defaultStubSymbol(for: aFn)
        )
        DataFlowSemaPhase().inheritDefaultArgumentValuesForOverrides(symbols: symbols, types: types)

        let records = MetadataEncoder().buildRecords(
            symbols: symbols, types: types, moduleName: "Scan",
            interner: interner, functionLinkNames: [:], includeSynthetic: false
        )
        let record = records.first { $0.fqName == "B.f" }
        #expect(record?.valueParameterHasDefaultValues == [true])
        #expect(record?.defaultStubExternalLinkName == "kk_fn_A_f_default")
    }

    @Test func testMetadataEncoderDecoderRoundTripForClassWithLayout() {
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_kk_ext_Box",
            fqName: "ext.Box",
            declaredFieldCount: 2,
            declaredInstanceSizeWords: 4,
            declaredVtableSize: 1,
            declaredItableSize: 1,
            superFQName: "ext.Base",
            fieldOffsets: "ext.Box.x@2,ext.Box.y@3",
            vtableSlots: "v2:ext.Box.get#0#0@0",
            itableSlots: "ext.IFace@0"
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)

        #expect(decoded.count == 1)
        let r = decoded[0]
        #expect(r.kind == .class)
        #expect(r.fqName == "ext.Box")
        #expect(r.declaredFieldCount == 2)
        #expect(r.declaredInstanceSizeWords == 4)
        #expect(r.declaredVtableSize == 1)
        #expect(r.declaredItableSize == 1)
        #expect(r.superFQName == "ext.Base")
        #expect(r.fieldOffsets == "ext.Box.x@2,ext.Box.y@3")
        #expect(r.vtableSlots == "v2:ext.Box.get#0#0@0")
        #expect(r.itableSlots == "ext.IFace@0")
    }

    @Test func testMetadataRoundTripPreservesObjectLazyInitializerLink() throws {
        let record = MetadataRecord(
            kind: .object,
            mangledName: "_kk_ext_Singleton",
            fqName: "ext.Singleton",
            objectInitializerLinkName: "_kk_object_init",
            objectLazyInitializerLinkName: "_kk_object_lazy_init"
        )

        let serialized = MetadataEncoder().serialize([record])
        #expect(serialized.contains("objectLazyInitLink=_kk_object_lazy_init"))

        let decoded = try #require(MetadataDecoder().decode(serialized).first)
        #expect(decoded.objectInitializerLinkName == "_kk_object_init")
        #expect(decoded.objectLazyInitializerLinkName == "_kk_object_lazy_init")
    }

    @Test func testSyntheticValueClassAnchorPreservesUnderlyingTypeMetadata() throws {
        let encoder = MetadataEncoder()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()

        let stableRef = symbols.define(
            kind: .class,
            name: interner.intern("StableRef"),
            fqName: [
                interner.intern("kotlinx"),
                interner.intern("cinterop"),
                interner.intern("StableRef"),
            ],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .valueType]
        )
        symbols.setValueClassUnderlyingType(types.intType, for: stableRef)
        symbols.setNominalLayout(
            NominalLayout(
                objectHeaderWords: 2,
                instanceFieldCount: 0,
                instanceSizeWords: 2,
                fieldOffsets: [:],
                vtableSlots: [:],
                itableSlots: [:],
                superClass: nil
            ),
            for: stableRef
        )

        let records = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Stdlib",
            interner: interner,
            functionLinkNames: [:],
            includeSynthetic: false,
            includeSyntheticNominalAnchors: true
        )

        let record = try #require(records.first { $0.fqName == "kotlinx.cinterop.StableRef" })
        #expect(record.isValueClass)
        #expect(record.valueClassUnderlyingTypeSig == "I")

        let serialized = encoder.serialize(records)
        #expect(serialized.contains("fq=kotlinx.cinterop.StableRef"))
        #expect(serialized.contains("valueClass=1 valueUnderlying=I"))

        let decoded = MetadataDecoder().decode(serialized)
        let decodedRecord = try #require(decoded.first { $0.fqName == "kotlinx.cinterop.StableRef" })
        #expect(decodedRecord.valueClassUnderlyingTypeSig == "I")
    }

    @Test func testMetadataEncoderDecoderRoundTripForDataClassFlag() {
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_kk_data_Point",
            fqName: "demo.Point",
            isDataClass: true
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(serialized.contains("dataClass=1"))

        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].isDataClass)
        #expect(!decoded[0].isSealedClass)
    }

    @Test func testMetadataEncoderDecoderRoundTripForOpenClassFlag() {
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_kk_open_Base",
            fqName: "demo.Base",
            isOpenClass: true
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(serialized.contains("openClass=1"))

        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].isOpenClass)
    }

    @Test func testMetadataModalityRoundTripsForNominalsAndMembers() {
        let records = [
            MetadataRecord(
                kind: .class,
                mangledName: "_kk_abstract_Collection",
                fqName: "demo.AbstractCollection",
                isOpenClass: true,
                modality: .abstract
            ),
            MetadataRecord(
                kind: .function,
                mangledName: "_kk_open_iterator",
                fqName: "demo.AbstractCollection.iterator",
                modality: .open
            ),
            MetadataRecord(
                kind: .property,
                mangledName: "_kk_abstract_size",
                fqName: "demo.AbstractCollection.size",
                modality: .abstract
            ),
        ]
        let serialized = MetadataEncoder().serialize(records)
        #expect(serialized.contains("modality=abstract"))
        #expect(serialized.contains("modality=open"))

        let decoded = MetadataDecoder().decode(serialized)
        #expect(decoded.map(\.modality) == [.abstract, .open, .abstract])

        let legacy = MetadataDecoder().decode(
            "symbols=1\nfunction _kk_legacy fq=demo.legacy schema=v1 arity=0 sig=F0<I>\n"
        )
        #expect(legacy.count == 1)
        #expect(legacy[0].modality == .final)
    }

    @Test func testMetadataEncoderDecoderRoundTripForSealedClassFlag() {
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_kk_sealed_Shape",
            fqName: "demo.Shape",
            isSealedClass: true
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(serialized.contains("sealedClass=1"))

        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(!decoded[0].isDataClass)
        #expect(decoded[0].isSealedClass)
    }

    @Test func testMetadataEncoderDecoderRoundTripForAnnotations() {
        let annotations = [
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.Deprecated",
                arguments: ["Use newMethod instead"],
                useSiteTarget: nil
            ),
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.jvm.JvmStatic",
                arguments: [],
                useSiteTarget: "get"
            ),
        ]
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_kk_old",
            fqName: "demo.oldMethod",
            annotations: annotations
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(serialized.contains("annotations="))

        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].annotations.count == 2)
        #expect(decoded[0].annotations[0].annotationFQName == "kotlin.Deprecated")
        #expect(decoded[0].annotations[0].arguments == ["Use newMethod instead"])
        #expect(decoded[0].annotations[0].useSiteTarget == nil)
        #expect(decoded[0].annotations[1].annotationFQName == "kotlin.jvm.JvmStatic")
        #expect(decoded[0].annotations[1].arguments == [])
        #expect(decoded[0].annotations[1].useSiteTarget == "get")
    }

    @Test func testMetadataEncoderDecoderRoundTripForWasExperimentalAnnotation() {
        let annotations = [
            MetadataAnnotationRecord(
                annotationFQName: "kotlin.WasExperimental",
                arguments: ["markerClass = demo.ExperimentalApi::class"],
                useSiteTarget: nil
            ),
        ]
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_kk_stable_api",
            fqName: "demo.stableApi",
            annotations: annotations
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])

        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].annotations.count == 1)
        #expect(decoded[0].annotations[0].annotationFQName == "kotlin.WasExperimental")
        #expect(decoded[0].annotations[0].arguments == ["markerClass = demo.ExperimentalApi::class"])
        #expect(decoded[0].annotations[0].useSiteTarget == nil)
    }

    @Test func testMetadataEncoderDecoderRoundTripForDataAndSealedBothSet() {
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_kk_ext_Weird",
            fqName: "ext.Weird",
            declaredFieldCount: 0,
            declaredInstanceSizeWords: 0,
            isDataClass: true,
            isSealedClass: true
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(serialized.contains("dataClass=1"))
        #expect(serialized.contains("sealedClass=1"))

        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].kind == .class)
        #expect(decoded[0].fqName == "ext.Weird")
        #expect(decoded[0].isDataClass)
        #expect(decoded[0].isSealedClass)
    }

    @Test func testMetadataDecoderRejectsRecordsWithoutSchema() {
        let legacy = """
        symbols=1
        class _kk_ext_C fq=ext.C fields=0 layoutWords=3 vtable=0 itable=0
        """
        let decoder = MetadataDecoder()
        #expect(decoder.decode(legacy).isEmpty)
        let current = legacy.replacingOccurrences(of: "fq=ext.C", with: "fq=ext.C schema=v1")
        let decoded = decoder.decode(current)
        #expect(decoded.count == 1)
        #expect(decoded[0].kind == .class)
        #expect(decoded[0].fqName == "ext.C")
    }

    @Test func testMetadataDecoderRejectsRecordsWithUnsupportedSchema() {
        let future = """
        symbols=1
        class _kk_ext_C fq=ext.C schema=v2 fields=0 layoutWords=3 vtable=0 itable=0
        """
        let decoder = MetadataDecoder()
        let decoded = decoder.decode(future)
        #expect(decoded.count == 0)
    }

    @Test func testMetadataRoundTripMultipleRecords() {
        let records = [
            MetadataRecord(
                kind: .class,
                mangledName: "_kk_Point",
                fqName: "demo.Point",
                declaredFieldCount: 2,
                declaredInstanceSizeWords: 4,
                isDataClass: true,
                annotations: [
                    MetadataAnnotationRecord(annotationFQName: "kotlin.Serializable"),
                ]
            ),
            MetadataRecord(
                kind: .function,
                mangledName: "_kk_demo_greet",
                fqName: "demo.greet",
                arity: 1,
                isSuspend: true,
                typeSignature: "F1<S,U>"
            ),
            MetadataRecord(
                kind: .property,
                mangledName: "_kk_demo_name",
                fqName: "demo.name",
                typeSignature: "S"
            ),
        ]
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize(records)
        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)

        #expect(decoded.count == 3)

        #expect(decoded[0].kind == .class)
        #expect(decoded[0].fqName == "demo.Point")
        #expect(decoded[0].isDataClass)
        #expect(decoded[0].annotations.count == 1)
        #expect(decoded[0].annotations[0].annotationFQName == "kotlin.Serializable")

        #expect(decoded[1].kind == .function)
        #expect(decoded[1].fqName == "demo.greet")
        #expect(decoded[1].arity == 1)
        #expect(decoded[1].isSuspend)
        #expect(decoded[1].typeSignature == "F1<S,U>")

        #expect(decoded[2].kind == .property)
        #expect(decoded[2].fqName == "demo.name")
        #expect(decoded[2].typeSignature == "S")
    }

    @Test func testMetadataImportRestoresDataClassFlagViaLibrary() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "ExtDataClass",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .class, mangledName: "_kk_Point", fqName: "ext.Point",
                           declaredFieldCount: 2, declaredInstanceSizeWords: 4, declaredVtableSize: 0,
                           declaredItableSize: 0, isDataClass: true),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "DataClassImport",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)
            let pointSymbol = sema.symbols.lookupAll(fqName: ["ext", "Point"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.kind == .class }
            #expect(pointSymbol != nil)
            #expect(pointSymbol?.flags.contains(.dataType) ?? false)
            #expect(!(pointSymbol?.flags.contains(.sealedType) ?? true))
        }
    }

    @Test func testMetadataImportRestoresOpenClassFlagViaLibrary() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "ExtOpenClass",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .class, mangledName: "_kk_Base", fqName: "ext.Base",
                           declaredFieldCount: 0, declaredInstanceSizeWords: 2, declaredVtableSize: 0,
                           declaredItableSize: 0, isOpenClass: true),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "OpenClassImport",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)
            let baseSymbol = sema.symbols.lookupAll(fqName: ["ext", "Base"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.kind == .class }
            #expect(baseSymbol != nil)
            #expect(baseSymbol?.flags.contains(.openType) ?? false)
            #expect(!(baseSymbol?.flags.contains(.sealedType) ?? true))
        }
    }

    // BUG-KSP-1217-PHANTOM-TYPE-PARAMS: a function's type parameter is
    // "phantom" when it is declared but never referenced by the receiver,
    // value parameters, or return type -- only used inside the function body
    // via an explicit type argument (e.g.
    // `kotlin.native.concurrent.callContinuation1<T1>`). Metadata import used
    // to reconstruct `typeParameterSymbols` purely by scanning the decoded
    // function *type* structurally, silently dropping such parameters, so an
    // explicit-type-argument call like `callContinuation1<Int>()` failed
    // overload resolution with a bogus arity mismatch. `ext.phantom` below
    // mirrors `fun <T> Any.phantom(): Unit`: T is declared but unused in the
    // signature. Its own `typeParameter` record's fqName
    // (`ext.phantom.$1.T`) mirrors the `<ownerFQName>.$<id>.<name>` shape
    // `HeaderCollection.swift`'s `collectFunctionTypeParameters` caller emits
    // for a function's declared type parameters, which import now uses to
    // restore the correct type parameter count.
    @Test func testMetadataImportRestoresPhantomTypeParameterViaLibrary() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "ExtPhantomTypeParam",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_kk_ext_phantom", fqName: "ext.phantom",
                           typeSignature: "F0<RA,U>"),
            MetadataRecord(kind: .typeParameter, mangledName: "_kk_ext_phantom_T", fqName: "ext.phantom.$1.T"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "PhantomTypeParamImport",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)
            let phantomSymbol = sema.symbols.lookupAll(fqName: ["ext", "phantom"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.kind == .function }
            let phantomSymbolID = try #require(phantomSymbol?.id)
            let signature = try #require(sema.symbols.functionSignature(for: phantomSymbolID))
            #expect(signature.typeParameterSymbols.count == 1)
        }
    }

    @Test func testMetadataEncoderDecoderRoundTripPreservesCallableTypeParameters() {
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_kk_ext_pair",
            fqName: "ext.pair",
            arity: 1,
            typeSignature: "F1<T11,T11>",
            callableTypeParameterSignatures: ["T10", "T11"],
            reifiedTypeParameterIndices: [0]
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(serialized.contains("callTParams=T10,T11"))

        let decoded = MetadataDecoder().decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].callableTypeParameterSignatures == ["T10", "T11"])
    }

    // KUU-546: a "phantom" type parameter declared *before* a structural one
    // (e.g. `filterIsInstanceTo<reified R, C : MutableCollection<in R>>`,
    // where only C appears in the signature) cannot be positioned by the
    // structural scan or by the KSP-1217 count-only fallback. `callTParams`
    // records the declaration order per callable: index 0 restores R's
    // placeholder -- the same placeholder the bound `MutableCollection<in R>`
    // (`N<T10>` below) and `reified=0` reference.
    @Test func testMetadataImportRestoresInterspersedPhantomTypeParameterOrder() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "ExtInterspersedTypeParam",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .interface, mangledName: "_kk_ext_MC", fqName: "ext.MC"),
            MetadataRecord(kind: .function, mangledName: "_kk_ext_filterTo", fqName: "ext.filterTo", arity: 1,
                           typeSignature: "F1<T11,T11>", typeParameterUpperBoundsSignatures: [[], ["Lext.MC<N<T10>>;"]],
                           callableTypeParameterSignatures: ["T10", "T11"], reifiedTypeParameterIndices: [0]),
            MetadataRecord(kind: .typeParameter, mangledName: "_kk_ext_filterTo_R", fqName: "ext.filterTo.$1.R"),
            MetadataRecord(kind: .typeParameter, mangledName: "_kk_ext_filterTo_C", fqName: "ext.filterTo.$1.C"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "InterspersedTypeParamImport",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)
            let filterToSymbol = sema.symbols.lookupAll(fqName: ["ext", "filterTo"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .first { symbol in symbol.kind == .function }
            let filterToSymbolID = try #require(filterToSymbol?.id)
            let signature = try #require(sema.symbols.functionSignature(for: filterToSymbolID))
            #expect(signature.typeParameterSymbols.count == 2)
            #expect(signature.reifiedTypeParameterIndices == [0])
            // The structural parameter C (`T11`) must sit at index 1, leaving
            // index 0 for the phantom R (`T10`).
            guard case let .typeParam(paramTypeParam) = sema.types.kind(of: signature.parameterTypes[0]) else {
                Issue.record("expected the value parameter to be a type parameter reference")
                return
            }
            #expect(paramTypeParam.symbol == signature.typeParameterSymbols[1])
            // C's bound `MC<in R>` (self-contained stand-in for
            // `MutableCollection<in R>`) references the phantom R placeholder,
            // which is typeParameterSymbols[0].
            let bounds = signature.typeParameterUpperBoundsList[1]
            #expect(bounds.count == 1)
            guard case let .classType(boundClass) = sema.types.kind(of: bounds[0]),
                  case let .in(boundArg) = boundClass.args.first,
                  case let .typeParam(boundTypeParam) = sema.types.kind(of: boundArg)
            else {
                Issue.record("expected C's bound to be a class type over a type parameter")
                return
            }
            #expect(boundTypeParam.symbol == signature.typeParameterSymbols[0])
        }
    }

    // KUU-546: `.typeParameter` records are grouped by owner FQ name, so the
    // KSP-1217 fallback cannot disambiguate type parameters across overloads
    // that share one FQ name. `callTParams` lives on each function record, so
    // every overload restores its own declared list: here a fully-phantom
    // zero-arity overload declares 2 parameters while its sibling declares 1.
    @Test func testMetadataImportRestoresTypeParametersForOverloadedOwner() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "ExtOverloadedTypeParam",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_kk_ext_ov_a", fqName: "ext.ov",
                           typeSignature: "F0<U>", callableTypeParameterSignatures: ["T20", "T30"]),
            MetadataRecord(kind: .function, mangledName: "_kk_ext_ov_b", fqName: "ext.ov", arity: 1,
                           typeSignature: "F1<I,T21>", callableTypeParameterSignatures: ["T21"]),
            MetadataRecord(kind: .typeParameter, mangledName: "_kk_ext_ov_a_T", fqName: "ext.ov.$1.T"),
            MetadataRecord(kind: .typeParameter, mangledName: "_kk_ext_ov_a_U", fqName: "ext.ov.$1.U"),
            MetadataRecord(kind: .typeParameter, mangledName: "_kk_ext_ov_b_T", fqName: "ext.ov.$2.T"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "OverloadedTypeParamImport",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runToKIR(ctx)

            let sema = try #require(ctx.sema)
            let overloads = sema.symbols.lookupAll(fqName: ["ext", "ov"].map(ctx.interner.intern))
                .compactMap { sema.symbols.symbol($0) }
                .filter { $0.kind == .function }
            #expect(overloads.count == 2)
            let signatures = try overloads.map { try #require(sema.symbols.functionSignature(for: $0.id)) }
            let phantomOverload = try #require(signatures.first { $0.parameterTypes.isEmpty })
            #expect(phantomOverload.typeParameterSymbols.count == 2)
            let structuralOverload = try #require(signatures.first { $0.parameterTypes.count == 1 })
            #expect(structuralOverload.typeParameterSymbols.count == 1)
            guard case let .typeParam(returnTypeParam) = sema.types.kind(of: structuralOverload.returnType) else {
                Issue.record("expected the return type to be a type parameter reference")
                return
            }
            #expect(returnTypeParam.symbol == structuralOverload.typeParameterSymbols[0])
        }
    }

    // MARK: - MetadataDecoder.symbolKindFromMetadata Unit Tests

    @Test func testSymbolKindFromMetadataReturnsCorrectKindForAllTokens() {
        let decoder = MetadataDecoder()
        #expect(decoder.symbolKindFromMetadata("package") == .package)
        #expect(decoder.symbolKindFromMetadata("class") == .class)
        #expect(decoder.symbolKindFromMetadata("interface") == .interface)
        #expect(decoder.symbolKindFromMetadata("object") == .object)
        #expect(decoder.symbolKindFromMetadata("enumClass") == .enumClass)
        #expect(decoder.symbolKindFromMetadata("annotationClass") == .annotationClass)
        #expect(decoder.symbolKindFromMetadata("typeAlias") == .typeAlias)
        #expect(decoder.symbolKindFromMetadata("function") == .function)
        #expect(decoder.symbolKindFromMetadata("constructor") == .constructor)
        #expect(decoder.symbolKindFromMetadata("property") == .property)
        #expect(decoder.symbolKindFromMetadata("field") == .field)
        #expect(decoder.symbolKindFromMetadata("typeParameter") == .typeParameter)
        #expect(decoder.symbolKindFromMetadata("valueParameter") == .valueParameter)
        #expect(decoder.symbolKindFromMetadata("local") == .local)
        #expect(decoder.symbolKindFromMetadata("label") == .label)
    }

    @Test func testSymbolKindFromMetadataReturnsNilForUnknownToken() {
        let decoder = MetadataDecoder()
        #expect(decoder.symbolKindFromMetadata("") == nil)
        #expect(decoder.symbolKindFromMetadata("unknown") == nil)
        #expect(decoder.symbolKindFromMetadata("CLASS") == nil)
        #expect(decoder.symbolKindFromMetadata("Function") == nil)
        #expect(decoder.symbolKindFromMetadata("backingField") == .backingField)
    }

    // MARK: - MetadataDecoder Edge Cases

    @Test func testMetadataDecoderReturnsEmptyForEmptyInput() {
        let decoder = MetadataDecoder()
        #expect(decoder.decode("").count == 0)
    }

    @Test func testMetadataDecoderReturnsEmptyForOnlyHeader() {
        let decoder = MetadataDecoder()
        #expect(decoder.decode("symbols=5\n").count == 0)
    }

    @Test func testMetadataDecoderReturnsEmptyForWhitespaceOnly() {
        let decoder = MetadataDecoder()
        #expect(decoder.decode("   \n  \n").count == 0)
    }

    @Test func testMetadataDecoderSkipsLinesWithUnknownKind() {
        let metadata = """
        symbols=2
        unknownKind _kk_foo fq=demo.Foo schema=v1
        function _kk_bar fq=demo.bar schema=v1 arity=0 suspend=0 inline=0
        """
        let decoder = MetadataDecoder()
        let decoded = decoder.decode(metadata)
        #expect(decoded.count == 1)
        #expect(decoded[0].fqName == "demo.bar")
    }

    @Test func testMetadataDecoderSkipsLinesWithoutFqField() {
        let metadata = """
        symbols=1
        function _kk_bar arity=0 suspend=0 inline=0
        """
        let decoder = MetadataDecoder()
        let decoded = decoder.decode(metadata)
        #expect(decoded.count == 0)
    }

    @Test func testMetadataDecoderSkipsLinesWithEmptyFqField() {
        let metadata = """
        symbols=1
        function _kk_bar fq= arity=0 suspend=0 inline=0
        """
        let decoder = MetadataDecoder()
        let decoded = decoder.decode(metadata)
        #expect(decoded.count == 0)
    }

    @Test func testMetadataDecoderIgnoresTokensWithoutEqualsSign() {
        // Tokens without '=' should be silently skipped (except kind and mangledName)
        let metadata = """
        symbols=1
        function _kk_bar fq=demo.bar schema=v1 randomtoken arity=2 suspend=1 inline=0
        """
        let decoder = MetadataDecoder()
        let decoded = decoder.decode(metadata)
        #expect(decoded.count == 1)
        #expect(decoded[0].arity == 2)
        #expect(decoded[0].isSuspend)
    }

    @Test func testMetadataDecoderIgnoresUnknownKeyValuePairs() {
        let metadata = """
        symbols=1
        class _kk_Foo fq=demo.Foo schema=v1 futureKey=futureValue fields=1 layoutWords=2
        """
        let decoder = MetadataDecoder()
        let decoded = decoder.decode(metadata)
        #expect(decoded.count == 1)
        #expect(decoded[0].fqName == "demo.Foo")
        #expect(decoded[0].declaredFieldCount == 1)
    }

    // MARK: - MetadataEncoder Edge Cases

    @Test func testMetadataEncoderSerializeEmptyRecordsArray() {
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([])
        #expect(serialized == "symbols=0\n")
    }

    @Test func testMetadataEncoderDoesNotEmitDataClassWhenFalse() {
        let record = MetadataRecord(
            kind: .class,
            mangledName: "_kk_Foo",
            fqName: "demo.Foo"
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(!serialized.contains("dataClass="))
        #expect(!serialized.contains("sealedClass="))
        #expect(!serialized.contains("annotations="))
    }

    @Test func testMetadataEncoderDoesNotEmitAnnotationsWhenEmpty() {
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_kk_foo",
            fqName: "demo.foo",
            annotations: []
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(!serialized.contains("annotations="))
    }

    // MARK: - Round-Trip for Each Symbol Kind

    @Test func testMetadataRoundTripForPropertyWithTypeSignature() {
        let record = MetadataRecord(
            kind: .property,
            mangledName: "_kk_demo_name",
            fqName: "demo.name",
            typeSignature: "S"
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(serialized.contains("sig=S"))

        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].kind == .property)
        #expect(decoded[0].fqName == "demo.name")
        #expect(decoded[0].typeSignature == "S")
    }

    @Test func testMetadataRoundTripForFieldWithTypeSignature() {
        let record = MetadataRecord(
            kind: .field,
            mangledName: "_kk_demo_x",
            fqName: "demo.x",
            typeSignature: "I"
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(serialized.contains("sig=I"))

        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].kind == .field)
        #expect(decoded[0].typeSignature == "I")
    }

    @Test func testMetadataRoundTripForTypeAliasWithTypeSignature() {
        let record = MetadataRecord(
            kind: .typeAlias,
            mangledName: "_kk_demo_ID",
            fqName: "demo.ID",
            typeSignature: "L"
        )
        let encoder = MetadataEncoder()
        let serialized = encoder.serialize([record])
        #expect(serialized.contains("sig=L"))

        let decoder = MetadataDecoder()
        let decoded = decoder.decode(serialized)
        #expect(decoded.count == 1)
        #expect(decoded[0].kind == .typeAlias)
        #expect(decoded[0].fqName == "demo.ID")
        #expect(decoded[0].typeSignature == "L")
    }

    /// The lazy loader closure lives on the symbol table itself, so capturing
    /// the table strongly would retain the entire import state for the life of
    /// the process — leaking every compilation's symbols and decoded records.
    @Test func testLazyMetadataLoaderDoesNotRetainSymbolTable() throws {
        TestStdlibCache.shared.prepare()
        let stdlibPath = try #require(CompilerOptions.defaultStdlibLibraryPath)
        weak var weakSymbols: SymbolTable?
        weak var weakTypes: TypeSystem?
        do {
            let ctx = makeCompilationContext(
                inputs: [],
                moduleName: "LazyLoaderLifetime",
                includeStdlib: true,
                stdlibLibraryPath: stdlibPath
            )
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            let diagnostics = DiagnosticEngine()
            let importedInlineFunctions = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols,
                types: types,
                diagnostics: diagnostics,
                interner: ctx.interner,
                importedInlineFunctions: importedInlineFunctions
            )
            weakSymbols = symbols
            weakTypes = types
        }
        #expect(weakSymbols == nil, "SymbolTable must deallocate once the import scope ends")
        #expect(weakTypes == nil, "TypeSystem must deallocate once the import scope ends")
    }
}
#endif
