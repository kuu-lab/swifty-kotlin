@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct LibraryManifestSchemaTests {
    @Test(arguments: ["2.3.10", "2.4.20"])
    func currentLibrariesImport(languageVersion: String) throws {
        let result = try load([
            "formatVersion": 2,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": languageVersion,
            "target": targetSpelling,
            "compilerVersion": "0.1.0",
        ])
        #expect(result.imported)
        #expect(result.diagnostics.isEmpty)
    }

    @Test
    func legacyLibraryRequiresRebuild() throws {
        // Even a valid compact payload cannot rescue an obsolete manifest.
        let result = try load([
            "formatVersion": 1,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": "2.3.10",
            "target": targetSpelling,
            "compilerVersion": "0.1.0",
        ])
        #expect(!result.imported)
        #expect(result.diagnostics.map(\.code) == ["KSWIFTK-LIB-0010"])
        #expect(result.diagnostics.first?.message.contains("rebuild") == true)
    }

    @Test
    func warningOnlyCurrentLibraryImports() throws {
        let result = try load([
            "formatVersion": 2,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": 24,
            "target": "",
            "libraryKind": "other",
            "stdlibProfile": "custom",
            "stdlibManifestHash": "unused",
            "compilerVersion": "",
        ])
        #expect(result.imported)
        #expect(result.diagnostics.map(\.code) == ["KSWIFTK-LIB-0012", "KSWIFTK-LIB-0013", "KSWIFTK-LIB-0017"])
        #expect(result.diagnostics.map(\.severity) == [.warning, .warning, .warning])
    }

    @Test
    func absentAndWrongTypeFieldsUseMissingFieldDiagnostics() throws {
        let result = try load([
            "formatVersion": "1",
            "compilerVersion": true,
        ])
        #expect(!result.imported)
        #expect(result.diagnostics.map(\.code) == [
            "KSWIFTK-LIB-0010", "KSWIFTK-LIB-0011", "KSWIFTK-LIB-0012", "KSWIFTK-LIB-0013",
        ])
        #expect(result.diagnostics.map(\.severity) == [.error, .error, .warning, .warning])
        #expect(result.diagnostics.first?.message.hasPrefix("Missing or invalid 'formatVersion'") == true)
        #expect(result.diagnostics.dropFirst().first?.message.hasPrefix("Missing 'moduleName'") == true)
    }

    @Test(arguments: StdlibProfile.allCases)
    func matchingStdlibHashUsesDeclaredOrDefaultProfile(profile: StdlibProfile) throws {
        var fields: [String: Any] = [
            "formatVersion": 2,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": "2.4.20",
            "target": targetSpelling,
            "libraryKind": "stdlib",
            "stdlibManifestHash": BundledStdlib.manifestHash(profile: profile),
        ]
        if profile == .minimal {
            fields["stdlibProfile"] = profile.rawValue
        }
        let result = try load(fields, stdlibProfile: profile)
        #expect(result.imported)
        #expect(result.diagnostics.isEmpty)
    }

    @Test(arguments: [1, 2])
    func obsoleteStdlibWithoutOwnershipIndexRejectedBeforeImport(format: Int) throws {
        let result = try load([
            "formatVersion": format,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": "2.4.20",
            "target": targetSpelling,
            "libraryKind": "stdlib",
            "stdlibManifestHash": BundledStdlib.manifestHash(),
        ], stdlibProfile: .full, includeOwnershipIndex: false)
        #expect(!result.imported)
        let code = format == 1 ? "KSWIFTK-LIB-0010" : "KSWIFTK-LIB-0024"
        #expect(result.diagnostics.contains { $0.code == code && $0.message.contains("rebuild") })
    }

    @Test
    func missingStdlibTargetAndHashReject() throws {
        let result = try load([
            "formatVersion": 2,
            "moduleName": "ManifestExample",
            "kotlinLanguageVersion": "2.3.10",
            "target": "",
            "libraryKind": "stdlib",
            "stdlibProfile": "",
            "stdlibManifestHash": "",
        ], stdlibProfile: .full)
        #expect(!result.imported)
        #expect(result.diagnostics.map(\.code) == ["KSWIFTK-LIB-0013", "KSWIFTK-LIB-0022", "KSWIFTK-LIB-0020"])
        #expect(result.diagnostics.map(\.severity) == [.error, .error, .error])
        #expect(result.diagnostics.first?.message.hasPrefix("Missing 'target' in stdlib artifact") == true)
        #expect(result.diagnostics.dropFirst().first?.message.hasSuffix("is missing 'stdlibManifestHash'") == true)
    }

    @Test
    func stdlibReportsAllSchemaDiagnosticsInOrder() throws {
        let result = try load([
            "formatVersion": -1,
            "moduleName": "",
            "kotlinLanguageVersion": "3.0",
            "target": "other-target",
            "libraryKind": "other",
            "stdlibProfile": "custom",
            "stdlibManifestHash": "other-hash",
            "compilerVersion": "",
        ], stdlibProfile: .full)
        #expect(!result.imported)
        #expect(result.diagnostics.map(\.code) == [
            "KSWIFTK-LIB-0010", "KSWIFTK-LIB-0011", "KSWIFTK-LIB-0012", "KSWIFTK-LIB-0013",
            "KSWIFTK-LIB-0021", "KSWIFTK-LIB-0035", "KSWIFTK-LIB-0022", "KSWIFTK-LIB-0017",
            "KSWIFTK-LIB-0020",
        ])
        #expect(result.diagnostics.map(\.severity) == [
            .error, .error, .error, .error, .error, .error, .error, .warning, .error,
        ])
        #expect(result.diagnostics.first?.message.hasPrefix("Unsupported formatVersion -1") == true)
        #expect(result.diagnostics.first { $0.code == "KSWIFTK-LIB-0022" }?.message.hasSuffix(
            "compiler bundled stdlib hash '\(BundledStdlib.manifestHash())'"
        ) == true)
    }

    private var targetSpelling: String {
        let target = TargetTriple.hostDefault()
        return "\(target.arch)-\(target.vendor)-\(target.os)"
    }

    private func load(
        _ schemaFields: [String: Any],
        stdlibProfile: StdlibProfile? = nil,
        includeOwnershipIndex: Bool = true
    ) throws -> (imported: Bool, diagnostics: [Diagnostic]) {
        let fm = FileManager.default
        let library = fm.temporaryDirectory.appendingPathComponent("manifest-\(UUID()).kklib")
        try fm.createDirectory(at: library.appendingPathComponent("inline-kir"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: library) }

        var fields = schemaFields
        if fields["formatVersion"] as? Int == 2 { fields["sourceVarargStorageABI"] = "array-v1" }
        fields["metadata"] = "metadata.bin"
        fields["inlineKIRDir"] = "inline-kir"
        fields["objects"] = ["library.o"]
        try Data().write(to: library.appendingPathComponent("library.o"))

        let records = [
            MetadataRecord(kind: .function, mangledName: "manifest_example", fqName: "manifest.example", typeSignature: "F0<I>"),
        ]
        if stdlibProfile != nil, fields["formatVersion"] as? Int == 2, includeOwnershipIndex {
            fields["bundledMemberIndex"] = "bundled-members.bin"
            try BundledDeclarationIndex.precomputedMemberIndexData(records: records, interner: StringInterner())
                .write(to: library.appendingPathComponent("bundled-members.bin"))
        }
        try JSONSerialization.data(withJSONObject: fields).write(to: library.appendingPathComponent("manifest.json"))
        try MetadataEncoder().serializeCompactIndexed(records)
            .write(to: library.appendingPathComponent("metadata.bin"))

        let source = library.appendingPathComponent("consumer.kt")
        try "fun main() {}".write(to: source, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "Consumer",
            inputs: [source.path],
            outputPath: library.appendingPathComponent("consumer").path,
            emit: .kirDump,
            searchPaths: [library.path],
            target: .hostDefault(),
            includeStdlib: false,
            stdlibLibraryPath: stdlibProfile.map { _ in library.path },
            allowDefaultStdlibLibrary: false,
            stdlibProfile: stdlibProfile ?? .full
        )
        let diagnostics = DiagnosticEngine()
        let ctx = CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: diagnostics,
            interner: StringInterner()
        )
        try runSema(ctx)
        let symbols = try #require(ctx.sema).symbols
        let imported = symbols.lookup(fqName: ["manifest", "example"].map(ctx.interner.intern))
            .flatMap { symbols.symbol($0) }?.flags.contains(.importedLibrary) == true
        return (imported, diagnostics.diagnostics.filter { $0.code.hasPrefix("KSWIFTK-LIB-") })
    }
}

#if canImport(Testing)
@Suite
struct LibraryMetadataLayoutValidationTests {
    private func layoutFixture(_ records: [MetadataRecord], bodies: [Data]) throws -> IndexedMetadataFile {
        try #require(IndexedMetadataFile(data: MetadataEncoder().serializeCompactIndexedFixture(records, recordBodies: bodies)))
    }

    @Test(arguments: [
        "fields=-1",
        "fields=1000001",
        "fields=9223372036854775808",
        "fields=not-a-number",
        "layoutWords=-1",
        "layoutWords=invalid",
        "vtable=1000001",
        "itable=-1",
        "fieldOffsets=fixture.C.field@-1",
        "fieldOffsets=fixture.C.field@1000001",
        "vtableSlots=v2:fixture.C.call#0#0@9223372036854775808",
        "vtableSlots=v2:fixture.C.call#0#0@bad",
        "itableSlots=fixture.I@-1",
        "vtableSlots=v2:fixture.C.first@-1|fixture.C.second@2",
        "vtableSlots=v2:fixture.C.first#F2<I,I>@1|fixture.C.second@1000001",
        "vtableSlots=v2:fixture.C.first@1|fixture.C.second@",
        "fieldOffsets=fixture.C.field@1@1000001",
    ], [false, true])
    func rejectsOutOfRangeLayoutMetadata(layoutValue: String, predecoded: Bool) throws {
        let path = "fixture.kklib/metadata.bin"
        let file = try layoutFixture(
            [MetadataRecord(kind: .class, mangledName: "_", fqName: "fixture.C")],
            bodies: [Data("class _ fq=fixture.C schema=v1 \(layoutValue)\n".utf8)]
        )
        let entry = try #require(file.entries.first)
        if predecoded {
            // An unvalidated decoder read must never bypass layout validation.
            try #require(file.record(for: entry) != nil)
        }
        let diagnostics = DiagnosticEngine()
        let record = DataFlowSemaPhase().decodeImportedLibraryRecord(
            entry, in: file, path: path, diagnostics: diagnostics, interner: StringInterner()
        )
        #expect(record == nil)
        let diagnostic = try #require(diagnostics.diagnostics.first)
        #expect(diagnostics.diagnostics.count == 1)
        #expect(diagnostic.severity == .warning)
        #expect(diagnostic.code == "KSWIFTK-LIB-0003")
        #expect(diagnostic.message.hasSuffix("\(layoutValue) (expected 0...1000000)"))
    }

    @Test(arguments: ["", " schema=v2", " schema=v1"])
    func demandedProjectBodyRequiresCurrentSchema(marker: String) throws {
        let shell = MetadataRecord(kind: .function, mangledName: "_", fqName: "fixture.Schema")
        let body = "function _ fq=fixture.Schema\(marker) arity=0"
        let file = try layoutFixture([shell], bodies: [Data(body.utf8)])
        let entry = try #require(file.entries.first)
        let diagnostics = DiagnosticEngine()
        let record = DataFlowSemaPhase().decodeImportedLibraryRecord(
            entry, in: file, path: "fixture.kklib/metadata.bin", diagnostics: diagnostics, interner: StringInterner()
        )
        let current = marker == " schema=v1"
        #expect((record != nil) == current)
        #expect(diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-LIB-0024" && $0.message.contains("rebuild the library")
        } == !current)
    }

    @Test func rejectsOnlyTheFirstInvalidLayoutField() throws {
        let path = "fixture.kklib/metadata.bin"
        let metadata = """
        function _ fq=fixture.skipped schema=v1 fields=-1
        class _ fq=fixture.C schema=v1 vtableSlots=v2:key@bad@1|second@2 fields=-1 vtable=1000001
        """
        let file = try layoutFixture([
            MetadataRecord(kind: .function, mangledName: "_", fqName: "fixture.skipped"),
            MetadataRecord(kind: .class, mangledName: "_", fqName: "fixture.C"),
        ], bodies: metadata.split(separator: "\n").map { Data($0.utf8) })
        let diagnostics = DiagnosticEngine()
        let phase = DataFlowSemaPhase()
        let interner = StringInterner()
        let skipped = try #require(file.entries.first { $0.fqName == "fixture.skipped" })
        try #require(phase.decodeImportedLibraryRecord(
            skipped, in: file, path: path, diagnostics: diagnostics, interner: interner
        ) != nil)
        #expect(diagnostics.diagnostics.isEmpty)
        let nominal = try #require(file.entries.first { $0.fqName == "fixture.C" })
        #expect(phase.decodeImportedLibraryRecord(
            nominal, in: file, path: path, diagnostics: diagnostics, interner: interner
        ) == nil)
        #expect(diagnostics.diagnostics.map(\.message) == [
            "Invalid nominal layout value in metadata at \(path): fields=-1 (expected 0...1000000)",
        ])
    }

    @Test func malformedLayoutBodyIsValidatedOnlyOnDemand() throws {
        let library = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: library) }
        let target = defaultTargetTriple()
        try """
        {
          "formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "DemandLayout", "metadata": "metadata.bin",
          "kotlinLanguageVersion": "2.4.20", "target": "\(target.arch)-\(target.vendor)-\(target.os)"
        }
        """.write(to: library.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .class, mangledName: "_", fqName: "fixture.C"),
            MetadataRecord(kind: .class, mangledName: "_", fqName: "fixture.Unused"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "fixture.Forged"),
        ]
        let bodies = [
            Data("class _ fq=fixture.C schema=v1 fields=3 layoutWords=not-a-number".utf8),
            Data("class _ fq=fixture.Unused schema=v1 fields=also-invalid".utf8),
            // A non-nominal shell cannot bypass validation by supplying a nominal body.
            Data("class _ fq=fixture.Forged schema=v1 fields=invalid".utf8),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(records, recordBodies: bodies)
            .write(to: library.appendingPathComponent("metadata.bin"))
        let ctx = makeCompilationContext(inputs: [], searchPaths: [library.path], includeStdlib: false)
        let symbols = SymbolTable()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: ctx.options, symbols: symbols, types: types,
            diagnostics: diagnostics, interner: ctx.interner,
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let symbol = try #require(symbols.lookup(fqName: ["fixture", "C"].map(ctx.interner.intern)))
        let binding = try #require(work.importedBindings.first { $0.symbol == symbol })
        #expect(!binding.isMaterialized)
        #expect(diagnostics.diagnostics.isEmpty)
        symbols.ensureLazyImportedMetadataLoaded(for: symbol)
        #expect(binding.isMaterialized)
        // A malformed body may leave a registration shell, but no layout
        // fields from that body may be installed.
        #expect(binding.record.declaredFieldCount == nil)
        #expect(binding.record.declaredInstanceSizeWords == nil)
        #expect(diagnostics.diagnostics.count == 1)
        let warning = try #require(diagnostics.diagnostics.first)
        #expect(warning.code == "KSWIFTK-LIB-0003")
        #expect(warning.severity == .warning)
        #expect(warning.message.hasSuffix("layoutWords=not-a-number (expected 0...1000000)"))
        symbols.ensureLazyImportedMetadataLoaded(for: symbol)
        #expect(diagnostics.diagnostics.count == 1)
        let forged = try #require(symbols.lookup(fqName: ["fixture", "Forged"].map(ctx.interner.intern)))
        let forgedBinding = try #require(work.importedBindings.first { $0.symbol == forged })
        #expect(!forgedBinding.isMaterialized)
        #expect(diagnostics.diagnostics.count == 1)
        _ = symbols.functionSignature(for: forged)
        #expect(forgedBinding.isMaterialized)
        #expect(forgedBinding.record.kind == .function)
        #expect(forgedBinding.record.declaredFieldCount == nil)
        #expect(diagnostics.diagnostics.count == 2)
        let mismatch = try #require(diagnostics.diagnostics.last)
        #expect(mismatch.code == "KSWIFTK-LIB-0024")
        #expect(mismatch.severity == .error)
        #expect(mismatch.message.contains("does not match index kind"))
        #expect(mismatch.message.contains("fixture.Forged"))
        #expect(work.importedBindings.allSatisfy {
            $0.record.fqName != ["fixture", "Unused"].map(ctx.interner.intern) || !$0.isMaterialized
        })
    }

    @Test
    func restoresVtableSlotsFromKklibSearchPath() throws {
        let libDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: libDir) }
        let target = defaultTargetTriple()
        try """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "LayoutFixture",
          "metadata": "metadata.bin",
          "kotlinLanguageVersion": "2.4.20",
          "target": "\(target.arch)-\(target.vendor)-\(target.os)"
        }
        """.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)

        let slots = "v2:fixture.C.first#0#0@0|fixture.C.second#0#0@1"
        let records = [
            MetadataRecord(kind: .class, mangledName: "_", fqName: "fixture.C",
                           declaredVtableSize: 2, vtableSlots: slots),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "fixture.C.first", typeSignature: "F0<I>"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "fixture.C.second", typeSignature: "F0<I>"),
        ]
        let encoder = MetadataEncoder()
        let metadata = encoder.serializeCompactIndexed(records)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"))

        try withTemporaryFile(contents: "import fixture.C\nfun take(value: C): C = value") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [libDir.path], includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.isEmpty, "\(ctx.diagnostics.diagnostics)")
            let symbols = try #require(ctx.sema?.symbols)
            let owner = try #require(symbols.lookup(fqName: ["fixture", "C"].map(ctx.interner.intern)))
            let first = try #require(symbols.lookup(fqName: ["fixture", "C", "first"].map(ctx.interner.intern)))
            let second = try #require(symbols.lookup(fqName: ["fixture", "C", "second"].map(ctx.interner.intern)))
            let layout = try #require(symbols.nominalLayout(for: owner))
            #expect(layout.vtableSize == 2)
            #expect(layout.vtableSlots[first] == 0)
            #expect(layout.vtableSlots[second] == 1)
        }
    }

    @Test(arguments: [
        "fixture.C.first#0#0@0,fixture.C.second#0#0@1",
        "v2:property:fixture.C.value#0#0#I@0",
    ], [false, true])
    func obsoleteVtableSlotEncodingRequiresRebuild(slots: String, predecoded: Bool) throws {
        let path = "fixture.kklib/metadata.bin"
        let file = try layoutFixture(
            [MetadataRecord(kind: .class, mangledName: "_", fqName: "fixture.C")],
            bodies: [Data("class _ fq=fixture.C schema=v1 vtable=2 vtableSlots=\(slots)".utf8)]
        )
        let entry = try #require(file.entries.first)
        if predecoded { try #require(file.record(for: entry) != nil) }
        let diagnostics = DiagnosticEngine()
        #expect(DataFlowSemaPhase().decodeImportedLibraryRecord(
            entry, in: file, path: path, diagnostics: diagnostics, interner: StringInterner()
        ) == nil)
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LIB-0024"])
        let diagnostic = try #require(diagnostics.diagnostics.first)
        #expect(diagnostic.severity == .error)
        #expect(diagnostic.message.contains("rebuild"))
    }

    @Test func acceptsMaximumLayoutValuesForEmptyAndPopulatedLayouts() throws {
        let metadata = """
        class _ fq=fixture.Empty schema=v1 fields=1000000 layoutWords=1000000 vtable=1000000 itable=1000000
        class _ fq=fixture.Populated schema=v1 fields=1 fieldOffsets=fixture.Populated.field@1000000 vtableSlots=v2:fixture.Populated.call#0#0@1000000 itableSlots=fixture.IFace@1000000
        """
        let interner = StringInterner()
        let path = "fixture.kklib/metadata.bin"
        do {
            let file = try layoutFixture([
                MetadataRecord(kind: .class, mangledName: "_", fqName: "fixture.Empty"),
                MetadataRecord(kind: .class, mangledName: "_", fqName: "fixture.Populated"),
            ], bodies: metadata.split(separator: "\n").map { Data($0.utf8) })
            let diagnostics = DiagnosticEngine()
            let records = file.entries.compactMap { entry in
                DataFlowSemaPhase().decodeImportedLibraryRecord(
                    entry, in: file, path: path, diagnostics: diagnostics, interner: interner
                )
            }

            #expect(records.count == 2)
            #expect(diagnostics.diagnostics.isEmpty)
            #expect(records.first?.fieldOffsets.isEmpty == true)
            #expect(records.last?.fieldOffsets.first?.offset == 1_000_000)
            #expect(records.last?.vtableSlots.first?.slot == 1_000_000)
            #expect(records.last?.itableSlots.first?.slot == 1_000_000)

            let fixtureName = interner.intern("fixture")
            let emptyName = interner.intern("Empty")
            let populatedName = interner.intern("Populated")
            let fieldName = interner.intern("field")
            let callName = interner.intern("call")
            let interfaceName = interner.intern("IFace")
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            let emptyClass = symbols.define(
                kind: .class,
                name: emptyName,
                fqName: [fixtureName, emptyName],
                declSite: nil,
                visibility: .public
            )
            let populatedClass = symbols.define(
                kind: .class,
                name: populatedName,
                fqName: [fixtureName, populatedName],
                declSite: nil,
                visibility: .public
            )
            _ = symbols.define(
                kind: .field,
                name: fieldName,
                fqName: [fixtureName, populatedName, fieldName],
                declSite: nil,
                visibility: .public
            )
            let call = symbols.define(
                kind: .function,
                name: callName,
                fqName: [fixtureName, populatedName, callName],
                declSite: nil,
                visibility: .public
            )
            symbols.setFunctionSignature(
                FunctionSignature(parameterTypes: [], returnType: types.unitType, isSuspend: false),
                for: call
            )
            _ = symbols.define(
                kind: .interface,
                name: interfaceName,
                fqName: [fixtureName, interfaceName],
                declSite: nil,
                visibility: .public
            )

            let emptyRecord = try #require(records.first)
            symbols.setNominalLayoutHint(
                NominalLayoutHint(
                    declaredFieldCount: emptyRecord.declaredFieldCount,
                    declaredInstanceSizeWords: emptyRecord.declaredInstanceSizeWords,
                    declaredVtableSize: emptyRecord.declaredVtableSize,
                    declaredItableSize: emptyRecord.declaredItableSize
                ),
                for: emptyClass
            )
            let populatedRecord = try #require(records.last)
            DataFlowSemaPhase().applyImportedNominalLayout(
                record: populatedRecord,
                symbol: populatedClass,
                symbols: symbols,
                types: types,
                diagnostics: diagnostics,
                metadataPath: path,
                interner: interner
            )
            let populatedLayout = try #require(symbols.nominalLayout(for: populatedClass))
            #expect(populatedLayout.instanceSizeWords == 1_000_001)
            #expect(populatedLayout.vtableSize == 1_000_001)
            #expect(populatedLayout.itableSize == 1_000_001)

            DataFlowSemaPhase().synthesizeNominalLayouts(
                symbols: symbols,
                types: types,
                interner: interner,
                diagnostics: diagnostics
            )
            let emptyLayout = try #require(symbols.nominalLayout(for: emptyClass))
            #expect(emptyLayout.instanceFieldCount == 1_000_000)
            #expect(emptyLayout.instanceSizeWords == 1_000_002)
            #expect(emptyLayout.vtableSize == 1_000_000)
            #expect(emptyLayout.itableSize == 1_000_000)
            #expect(diagnostics.diagnostics.isEmpty)

            // Exercise the imported-layout path itself at the maximum field
            // count, without constructing a million metadata entries.
            let headerRecord = DataFlowSemaPhase.ImportedLibrarySymbolRecord(
                kind: .class, fqName: populatedRecord.fqName,
                declaredFieldCount: 1_000_000, fieldOffsets: populatedRecord.fieldOffsets
            )
            DataFlowSemaPhase().applyImportedNominalLayout(
                record: headerRecord, symbol: populatedClass, symbols: symbols, types: types,
                diagnostics: diagnostics, metadataPath: path, interner: interner
            )
            let headerLayout = try #require(symbols.nominalLayout(for: populatedClass))
            #expect(headerLayout.instanceFieldCount == 1_000_000)
            #expect(headerLayout.instanceSizeWords == 1_000_002)
            #expect(headerLayout.vtableSize == 0)
            #expect(headerLayout.itableSize == 0)
            #expect(diagnostics.diagnostics.isEmpty)

            let outOfRange = DataFlowSemaPhase.ImportedLibrarySymbolRecord(
                kind: .class, fqName: populatedRecord.fqName,
                declaredFieldCount: 1_000_001, fieldOffsets: populatedRecord.fieldOffsets
            )
            DataFlowSemaPhase().applyImportedNominalLayout(
                record: outOfRange, symbol: populatedClass, symbols: symbols, types: types,
                diagnostics: diagnostics, metadataPath: path, interner: interner
            )
            let invalid = try #require(diagnostics.diagnostics.first)
            #expect(diagnostics.diagnostics.count == 1)
            #expect(invalid.code == "KSWIFTK-LIB-0003")
            #expect(invalid.severity == .warning)
            #expect(symbols.nominalLayout(for: populatedClass)?.instanceFieldCount == 1_000_000)
            #expect(symbols.nominalLayout(for: populatedClass)?.instanceSizeWords == 1_000_002)
        }
    }
}
#endif
