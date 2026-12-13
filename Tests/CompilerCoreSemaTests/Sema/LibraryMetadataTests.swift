#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct LibraryMetadataLayoutValidationTests {
    @Test(arguments: [
        "fields=-1",
        "fields=1000001",
        "fields=9223372036854775808",
        "layoutWords=-1",
        "vtable=1000001",
        "itable=-1",
        "fieldOffsets=fixture.C.field@-1",
        "fieldOffsets=fixture.C.field@1000001",
        "vtableSlots=fixture.C.call#0#0@9223372036854775808",
        "itableSlots=fixture.I@-1",
        "vtableSlots=v2:fixture.C.first@-1|fixture.C.second@2",
        "vtableSlots=v2:fixture.C.first#F2<I,I>@1|fixture.C.second@1000001",
        "vtableSlots=fixture.C.first@1,fixture.C.second@",
        "fieldOffsets=fixture.C.field@1@1000001",
    ])
    func rejectsOutOfRangeLayoutMetadata(layoutValue: String) throws {
        try withTemporaryFile(contents: "class _ fq=fixture.C schema=v1 \(layoutValue)\n") { path in
            let diagnostics = DiagnosticEngine()
            let records = DataFlowSemaPhase().parseLibraryMetadata(
                path: path,
                diagnostics: diagnostics,
                interner: StringInterner()
            )

            #expect(records == nil)
            let diagnostic = try #require(diagnostics.diagnostics.first)
            #expect(diagnostics.diagnostics.count == 1)
            #expect(diagnostic.severity == .warning)
            #expect(diagnostic.code == "KSWIFTK-LIB-0003")
            #expect(diagnostic.message.hasSuffix("\(layoutValue) (expected 0...1000000)"))
        }
    }

    @Test func rejectsOnlyTheFirstInvalidLayoutField() throws {
        let metadata = """
        function _ fq=fixture.skipped fields=-1
        class _ fq=fixture.C vtableSlots=v2:key@bad@1|second@2 fields=-1 vtable=1000001
        """
        try withTemporaryFile(contents: metadata) { path in
            let diagnostics = DiagnosticEngine()
            let records = DataFlowSemaPhase().parseLibraryMetadata(
                path: path,
                diagnostics: diagnostics,
                interner: StringInterner()
            )

            #expect(records == nil)
            #expect(diagnostics.diagnostics.map(\.message) == [
                "Invalid nominal layout value in metadata at \(path): fields=-1 (expected 0...1000000)",
            ])
        }
    }

    @Test(arguments: [
        "a@\u{301}1",
        "b@9,\u{301}c@1",
        "v2:\u{301}a@bad|b@1",
        "v2:a@9|\u{301}b@1",
    ])
    func preservesCharacterBoundariesInLayoutSlots(value: String) {
        #expect(LeanParser.validateImportedNominalLayoutValue(
            value[...], kind: .vtableSlots, maximum: 2
        ) == true)
    }

    @Test func countsOnlyNonemptyLayoutEntriesEvenWhenTheyHaveNoIndex() {
        let value = String(repeating: "x,,", count: maximumImportedNominalLayoutValue)
        #expect(LeanParser.validateImportedNominalLayoutValue(
            value[...], kind: .legacySlots, maximum: maximumImportedNominalLayoutValue
        ) == true)
        #expect(LeanParser.validateImportedNominalLayoutValue(
            (value + "x")[...], kind: .legacySlots, maximum: maximumImportedNominalLayoutValue
        ) == false)
    }

    @Test(arguments: ["legacy", "v2", "compact"])
    func restoresVtableSlotsFromKklibSearchPath(format: String) throws {
        let libDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: libDir) }
        let target = defaultTargetTriple()
        try """
        {
          "formatVersion": 1,
          "moduleName": "LayoutFixture",
          "metadata": "metadata.bin",
          "kotlinLanguageVersion": "2.4.20",
          "target": "\(target.arch)-\(target.vendor)-\(target.os)"
        }
        """.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)

        let slots = format == "legacy"
            ? "fixture.C.first#0#0@0,fixture.C.second#0#0@1"
            : "v2:fixture.C.first#0#0@0|fixture.C.second#0#0@1"
        let records = [
            MetadataRecord(kind: .class, mangledName: "_", fqName: "fixture.C",
                           declaredVtableSize: 2, vtableSlots: slots),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "fixture.C.first", typeSignature: "F0<I>"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "fixture.C.second", typeSignature: "F0<I>"),
        ]
        let encoder = MetadataEncoder()
        let metadata = format == "compact"
            ? encoder.serializeCompactIndexed(records)
            : Data(encoder.serialize(records).utf8)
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

    @Test func acceptsMaximumLayoutValuesForEmptyAndPopulatedLayouts() throws {
        let metadata = """
        class _ fq=fixture.Empty schema=v1 fields=1000000 layoutWords=1000000 vtable=1000000 itable=1000000
        class _ fq=fixture.Populated schema=v1 fields=1 fieldOffsets=fixture.Populated.field@1000000 vtableSlots=fixture.Populated.call#0#0@1000000 itableSlots=fixture.IFace@1000000
        """
        let interner = StringInterner()
        try withTemporaryFile(contents: metadata) { path in
            let diagnostics = DiagnosticEngine()
            let records = DataFlowSemaPhase().parseLibraryMetadata(
                path: path,
                diagnostics: diagnostics,
                interner: interner
            )

            #expect(records?.count == 2)
            #expect(diagnostics.diagnostics.isEmpty)
            #expect(records?.first?.fieldOffsets.isEmpty == true)
            #expect(records?.last?.fieldOffsets.first?.offset == 1_000_000)
            #expect(records?.last?.vtableSlots.first?.slot == 1_000_000)
            #expect(records?.last?.itableSlots.first?.slot == 1_000_000)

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

            let emptyRecord = try #require(records?.first)
            symbols.setNominalLayoutHint(
                NominalLayoutHint(
                    declaredFieldCount: emptyRecord.declaredFieldCount,
                    declaredInstanceSizeWords: emptyRecord.declaredInstanceSizeWords,
                    declaredVtableSize: emptyRecord.declaredVtableSize,
                    declaredItableSize: emptyRecord.declaredItableSize
                ),
                for: emptyClass
            )
            let populatedRecord = try #require(records?.last)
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
        }
    }
}

@Suite
struct LibraryMetadataSignatureParsingTests {

    @Test func memberExtensionImportPreservesOwnerAndDefaultStubReceivers() throws {
        let fm = FileManager.default
        let libDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let manifest = """
        { "formatVersion": 1, "moduleName": "Receivers", "metadata": "metadata.bin" }
        """
        let metadata = """
        symbols=4
        class _ fq=receivers.Owner schema=v1
        class _ fq=receivers.Other schema=v1
        function _ fq=receivers.Owner.add schema=v1 arity=1 sig=F1<RI,I,I> memberExtension=1 default=1 defaultLink=owner_add_default link=owner_add
        function _ fq=receivers.Owner.other schema=v1 arity=0 sig=F0<RLreceivers.Other;,I> memberExtension=1 link=owner_other
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "Consumer", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: ImportedInlineFunctionStore()
            )
            #expect(!diagnostics.hasError)
            let owner = try #require(symbols.lookup(fqName: ["receivers", "Owner"].map(interner.intern)))
            let add = try #require(symbols.lookup(fqName: ["receivers", "Owner", "add"].map(interner.intern)))
            let other = try #require(symbols.lookup(fqName: ["receivers", "Owner", "other"].map(interner.intern)))
            #expect(symbols.memberExtensionOwnerSymbol(for: add) == owner)
            #expect(symbols.memberExtensionOwnerSymbol(for: other) == owner)
            let stub = SyntheticSymbolScheme.defaultStubSymbol(for: add)
            let signature = try #require(symbols.functionSignature(for: stub))
            #expect(signature.receiverType == nil)
            #expect(signature.parameterTypes.count == 4)
            let dispatchType = try #require(signature.parameterTypes.first)
            if case let .classType(classType) = types.kind(of: dispatchType) {
                #expect(classType.classSymbol == owner)
            } else {
                Issue.record("Expected the dispatch receiver before the extension receiver")
            }
            #expect(signature.parameterTypes.dropFirst().allSatisfy { $0 == types.intType })
            #expect(symbols.externalLinkName(for: stub) == "owner_add_default")
        }
    }

    @Test(arguments: [false, true], [false, true])
    func importedInlineParameterReturnPermissionsSurviveNormalization(indexed: Bool, explicit: Bool) throws {
        let fm = FileManager.default
        let libDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {"formatVersion": 1, "moduleName": "InlinePermissions", "metadata": "metadata.bin"}
        """
        let record = MetadataRecord(
            kind: .function,
            mangledName: "_kk_inline_permissions",
            fqName: "permissions.apply",
            arity: 3,
            isSuspend: false,
            isInline: true,
            typeSignature: "F3<F0<I>,F0<I>,F0<I>,I>",
            valueParameterAllowsNonLocalReturn: explicit ? [false, false, true] : []
        )
        let encoder = MetadataEncoder()
        let metadata = indexed ? encoder.serializeIndexed([record]) : encoder.serialize([record])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let phase = DataFlowSemaPhase()
            let work = phase.loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols,
                types: types,
                diagnostics: diagnostics,
                interner: interner,
                importedInlineFunctions: ImportedInlineFunctionStore()
            )
            let symbol = try #require(symbols.lookup(fqName: ["permissions", "apply"].map(interner.intern)))
            let expectedPermissions = explicit ? [false, false, true] : [true, true, true]
            #expect(symbols.functionSignature(for: symbol)?.valueParameterAllowsNonLocalReturn == expectedPermissions)
            #expect(symbols.functionSignature(for: symbol)?.hasExplicitInlineParameterMetadata == explicit)
            phase.normalizeImportedLibraryMemberSignatures(
                work, symbols: symbols, types: types, diagnostics: diagnostics, interner: interner
            )
            #expect(symbols.functionSignature(for: symbol)?.valueParameterAllowsNonLocalReturn == expectedPermissions)
            #expect(symbols.functionSignature(for: symbol)?.hasExplicitInlineParameterMetadata == explicit)
            #expect(!diagnostics.hasError)
        }
    }

    @Test func testDeeplyNestedNullableSignatureDoesNotCrashAndEmitsWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)

        let nesting = 1000
        let prefix = String(repeating: "Q<", count: nesting)
        let suffix = String(repeating: ">", count: nesting)
        let sig = prefix + "I" + suffix

        let manifest = """
        {
          "formatVersion": 1,
          "moduleName": "DeepNest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = "symbols=1\nproperty _ fq=deepnest.x schema=v1 sig=\(sig)\n"
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "DeepNestApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let inlineFns = ImportedInlineFunctionStore()

            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols,
                types: types,
                diagnostics: diagnostics,
                interner: interner,
                importedInlineFunctions: inlineFns
            )

            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
            #expect(warnings.count == 1, "Expected a single malformed-signature warning for recursion depth, got: \(diagnostics.diagnostics.map(\.code))")
            let xSymbol = symbols.lookupAll(fqName: ["deepnest", "x"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { symbol in symbol.kind == .property }
            #expect(xSymbol != nil, "Property symbol should still be imported despite the malformed signature")
        }
    }

    @Test func testDeeplyNestedValueClassUnderlyingSignatureDoesNotCrashAndEmitsWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)

        let nesting = 1000
        let prefix = String(repeating: "Q<", count: nesting)
        let suffix = String(repeating: ">", count: nesting)
        let sig = prefix + "I" + suffix

        let manifest = """
        {
          "formatVersion": 1,
          "moduleName": "ValueClassDeepNest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = "symbols=1\nclass _ fq=vc.deep schema=v1 valueClass=1 valueUnderlying=\(sig)\n"
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "ValueClassDeepNestApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let inlineFns = ImportedInlineFunctionStore()

            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols,
                types: types,
                diagnostics: diagnostics,
                interner: interner,
                importedInlineFunctions: inlineFns
            )

            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
            #expect(warnings.count == 1, "Expected a single malformed-signature warning for value class underlying recursion depth, got: \(diagnostics.diagnostics.map(\.code))")
        }
    }

    @Test func testSignatureAtDepthLimitParsesWithoutWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)

        // The leaf adds one parser call, so 63 wrappers exercise the 64-call limit.
        let nesting = 63
        let prefix = String(repeating: "Q<", count: nesting)
        let suffix = String(repeating: ">", count: nesting)
        let sig = prefix + "I" + suffix

        let manifest = """
        {
          "formatVersion": 1,
          "moduleName": "AtDepthLimit",
          "metadata": "metadata.bin"
        }
        """
        let metadata = "symbols=1\nproperty _ fq=atdepth.x schema=v1 sig=\(sig)\n"
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "AtDepthLimitApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let inlineFns = ImportedInlineFunctionStore()

            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols,
                types: types,
                diagnostics: diagnostics,
                interner: interner,
                importedInlineFunctions: inlineFns
            )

            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
            #expect(warnings.isEmpty, "Expected a 63-deep nullable signature to parse within the depth limit: \(diagnostics.diagnostics.map(\.code))")
            let xSymbol = symbols.lookupAll(fqName: ["atdepth", "x"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { symbol in symbol.kind == .property }
            #expect(xSymbol != nil, "Property 'x' should be imported")
        }
    }

    @Test func testByteAndShortSignaturesParseWithoutWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)

        let manifest = """
        {
          "formatVersion": 1,
          "moduleName": "ByteShortSig",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=2
        property _ fq=byte.x schema=v1 sig=B
        property _ fq=short.y schema=v1 sig=S
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "ByteShortSigApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let inlineFns = ImportedInlineFunctionStore()

            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols,
                types: types,
                diagnostics: diagnostics,
                interner: interner,
                importedInlineFunctions: inlineFns
            )

            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
            #expect(warnings.isEmpty, "Expected Byte/Short signatures to parse without malformed-signature warnings: \(diagnostics.diagnostics.map(\.code))")

            let byteX = symbols.lookupAll(fqName: ["byte", "x"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { symbol in symbol.kind == .property }
            let shortY = symbols.lookupAll(fqName: ["short", "y"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { symbol in symbol.kind == .property }
            #expect(byteX != nil, "Property 'x' should be imported")
            #expect(shortY != nil, "Property 'y' should be imported")
            #expect(byteX.map({ symbols.propertyType(for: $0.id) }) == types.byteType, "Byte signature should resolve to byteType")
            #expect(shortY.map({ symbols.propertyType(for: $0.id) }) == types.shortType, "Short signature should resolve to shortType")
        }
    }
}
#endif
