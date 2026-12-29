#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct LibraryMetadataSignatureParsingTests {

    @Test func importedNestedCallableParametersAndCallsInPlaceMasks() throws {
        let cases: [([InvocationKind?], [(Int, InvocationKind)])] = [
            ([.exactlyOnce, nil, .atLeastOnce], [(0, .exactlyOnce)]),
            ([nil, .atMostOnce], [(1, .atMostOnce)]),
            ([.unknown], [(0, .unknown)]),
            ([], []),
        ]
        for (mask, expected) in cases {
            let interner = StringInterner()
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            let diagnostics = DiagnosticEngine()
            let name = interner.intern("probe")
            let fqName = [interner.intern("fixture"), name]
            let owner = symbols.define(
                kind: .function, name: name, fqName: fqName,
                declSite: nil, visibility: .public
            )
            let record = DataFlowSemaPhase.ImportedLibrarySymbolRecord(
                kind: .function, fqName: fqName, arity: 2,
                valueParameterCallsInPlaceKinds: mask,
                typeSignature: "F2<C1<T3>,RT1,F1<C1<T4>,RT1,T2,T0>,F0<T3>,T5>"
            )
            let signature = DataFlowSemaPhase().importedFunctionSignature(
                record: record, ownerSymbol: owner, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner, metadataPath: "fixture"
            )
            #expect(diagnostics.diagnostics.isEmpty)
            #expect(signature.contextReceiverTypes.count == 1)
            #expect(signature.receiverType != nil)
            #expect(signature.parameterTypes.count == 2)
            let first = try #require(signature.parameterTypes.first)
            guard case let .functionType(nested) = types.kind(of: first),
                  case let .typeParam(t0) = types.kind(of: nested.returnType) else {
                Issue.record("Expected nested function with T0 return type")
                return
            }
            #expect(nested.contextReceivers.count == 1)
            #expect(nested.receiver != nil)
            #expect(signature.typeParameterSymbols.map(\.rawValue) == (0 ..< 6).map {
                t0.symbol.rawValue - Int32($0)
            })
            #expect(signature.valueParameterSymbols.count == 2)
            let effects = symbols.contractCallsInPlaceEffects(for: owner)
            #expect(effects.count == expected.count)
            for (effect, row) in zip(effects, expected) {
                guard signature.valueParameterSymbols.indices.contains(row.0) else {
                    Issue.record("Missing imported value parameter at index \(row.0)")
                    continue
                }
                #expect(effect.parameterSymbol == signature.valueParameterSymbols[row.0])
                #expect(effect.kind == row.1)
            }
        }
    }

    @Test func memberExtensionImportPreservesOwnerAndDefaultStubReceivers() throws {
        let fm = FileManager.default
        let libDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let manifest = """
        { "formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "Receivers", "metadata": "metadata.bin" }
        """
        let metadata = """
        symbols=4
        class _ fq=receivers.Owner schema=v1
        class _ fq=receivers.Other schema=v1
        function _ fq=receivers.Owner.add schema=v1 arity=1 sig=F1<RI,I,I> memberExtension=1 default=1 defaultLink=owner_add_default link=owner_add
        function _ fq=receivers.Owner.other schema=v1 arity=0 sig=F0<RLreceivers.Other;,I> memberExtension=1 link=owner_other
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .class, mangledName: "_", fqName: "receivers.Owner"),
            MetadataRecord(kind: .class, mangledName: "_", fqName: "receivers.Other"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "receivers.Owner.add", arity: 1,
                           isMemberExtension: true, typeSignature: "F1<RI,I,I>",
                           valueParameterHasDefaultValues: [true], defaultStubExternalLinkName: "owner_add_default",
                           externalLinkName: "owner_add"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "receivers.Owner.other", arity: 0,
                           isMemberExtension: true, typeSignature: "F0<RLreceivers.Other;,I>", externalLinkName: "owner_other"),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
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
            try #require(symbols.functionSignature(for: add) != nil)
            try #require(symbols.functionSignature(for: other) != nil)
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

    @Test(arguments: [false, true])
    func importedInlineParameterReturnPermissionsSurviveNormalization(explicit: Bool) throws {
        let fm = FileManager.default
        let libDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {"formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "InlinePermissions", "metadata": "metadata.bin"}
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
        let metadata = encoder.serializeCompactIndexed([record])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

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

    @Test func testTypeParameterSignatureRejectsUnrepresentableIndices() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let owner = ["metadata", "Owner"].map(interner.intern)

        let valid: [(String, Int32)] = [
            ("T0", -1_000_000),
            ("T1", -1_000_001),
            ("T2146483647", Int32.min + 1),
            ("T2146483648", Int32.min),
        ]
        for (token, expected) in valid {
            let diagnostics = DiagnosticEngine()
            let parsed = try #require(phase.decodeImportedTypeSignature(
                token: token, symbols: symbols, types: types, interner: interner,
                diagnostics: diagnostics, metadataPath: "type-parameters.meta", ownerFQName: owner
            ))
            if case let .typeParam(parameter) = types.kind(of: parsed) {
                #expect(parameter.symbol.rawValue == expected)
                #expect(parameter.nullability == .nonNull)
            } else {
                Issue.record("Expected type parameter for \(token)")
            }
            #expect(diagnostics.diagnostics.isEmpty)
        }

        for token in ["T2146483649", "T2147483647", "T2147483648", "T4294967296", "T9223372036854775808"] {
            let diagnostics = DiagnosticEngine()
            let typeCount = types.internedTypeCount
            let parsed = phase.decodeImportedTypeSignature(
                token: token, symbols: symbols, types: types, interner: interner,
                diagnostics: diagnostics, metadataPath: "type-parameters.meta", ownerFQName: owner
            )
            #expect(parsed == nil)
            #expect(types.internedTypeCount == typeCount)
            #expect(diagnostics.diagnostics.count == 1)
            let warning = try #require(diagnostics.diagnostics.first)
            #expect(warning.code == "KSWIFTK-LIB-0003")
            #expect(warning.severity == .warning)
            #expect(warning.message == "Malformed type signature in metadata at type-parameters.meta: \(token) (metadata.Owner)")
        }
    }

    @Test func testDeeplyNestedNullableSignatureDoesNotCrashAndEmitsWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let nesting = 1000
        let prefix = String(repeating: "Q<", count: nesting)
        let suffix = String(repeating: ">", count: nesting)
        let sig = prefix + "I" + suffix

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "DeepNest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = "symbols=1\nproperty _ fq=deepnest.x schema=v1 sig=\(sig)\n"
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [MetadataRecord(kind: .property, mangledName: "_", fqName: "deepnest.x")]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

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

            let symbol = try #require(symbols.lookup(fqName: ["deepnest", "x"].map(interner.intern)))
            _ = symbols.propertyType(for: symbol)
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
        defer { try? fm.removeItem(at: libDir) }

        let nesting = 1000
        let prefix = String(repeating: "Q<", count: nesting)
        let suffix = String(repeating: ">", count: nesting)
        let sig = prefix + "I" + suffix

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "ValueClassDeepNest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = "symbols=1\nclass _ fq=vc.deep schema=v1 valueClass=1 valueUnderlying=\(sig)\n"
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [MetadataRecord(kind: .class, mangledName: "_", fqName: "vc.deep", isValueClass: true)]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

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

            let symbol = try #require(symbols.lookup(fqName: ["vc", "deep"].map(interner.intern)))
            symbols.ensureLazyImportedMetadataLoaded(for: symbol)
            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
            #expect(warnings.count == 1, "Expected a single malformed-signature warning for value class underlying recursion depth, got: \(diagnostics.diagnostics.map(\.code))")
        }
    }

    @Test func testSignatureAtDepthLimitParsesWithoutWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        // The leaf adds one parser call, so 63 wrappers exercise the 64-call limit.
        let nesting = 63
        let prefix = String(repeating: "Q<", count: nesting)
        let suffix = String(repeating: ">", count: nesting)
        let sig = prefix + "I" + suffix

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "AtDepthLimit",
          "metadata": "metadata.bin"
        }
        """
        let metadata = "symbols=1\nproperty _ fq=atdepth.x schema=v1 sig=\(sig)\n"
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [MetadataRecord(kind: .property, mangledName: "_", fqName: "atdepth.x")]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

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

            let symbol = try #require(symbols.lookup(fqName: ["atdepth", "x"].map(interner.intern)))
            _ = symbols.propertyType(for: symbol)
            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
            #expect(warnings.isEmpty, "Expected a 63-deep nullable signature to parse within the depth limit: \(diagnostics.diagnostics.map(\.code))")
            let xSymbol = symbols.lookupAll(fqName: ["atdepth", "x"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { symbol in symbol.kind == .property }
            #expect(xSymbol != nil, "Property 'x' should be imported")
        }
    }

    @Test func testMetadataPrefixProbesPreservePartialAndCompleteTokens() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let owner = ["prefix", "Owner"].map(interner.intern)

        let primitives: [(String, TypeID)] = [
            ("F", types.floatType), ("S", types.shortType), ("U", types.unitType),
            ("UB", types.ubyteType), ("US", types.ushortType),
            ("UI", types.uintType), ("UJ", types.ulongType),
            ("Q<UI>", types.makeNullable(types.uintType)),
            ("P<S>", types.withNullability(.platformType, for: types.shortType)),
        ]
        for (token, expected) in primitives {
            let diagnostics = DiagnosticEngine()
            let parsed = phase.decodeImportedTypeSignature(
                token: token, symbols: symbols, types: types, interner: interner,
                diagnostics: diagnostics, metadataPath: "prefix.meta", ownerFQName: owner
            )
            #expect(parsed == expected)
            #expect(diagnostics.diagnostics.isEmpty)
        }

        for (prefix, suspend, reference) in [
            ("F", false, false), ("SF", true, false),
            ("KF", false, true), ("KSF", true, true),
        ] {
            let diagnostics = DiagnosticEngine()
            let parsed = try #require(phase.decodeImportedTypeSignature(
                token: "\(prefix)0<UI>", symbols: symbols, types: types, interner: interner,
                diagnostics: diagnostics, metadataPath: "prefix.meta", ownerFQName: owner
            ))
            if case let .functionType(function) = types.kind(of: parsed) {
                #expect(function.isSuspend == suspend)
                #expect(function.isCallableReference == reference)
                #expect(function.params.isEmpty)
                #expect(function.returnType == types.uintType)
            } else {
                Issue.record("Expected function type for \(prefix)")
            }
            #expect(diagnostics.diagnostics.isEmpty)
        }

        for token in [
            "Q", "Q<", "P", "P<", "K", "KS", "KSF", "KF", "SF", "KC", "KC<",
            "X", "X<", "UX", "KSF0<UI", "U\u{301}B",
        ] {
            let diagnostics = DiagnosticEngine()
            let parsed = phase.decodeImportedTypeSignature(
                token: token, symbols: symbols, types: types, interner: interner,
                diagnostics: diagnostics, metadataPath: "prefix.meta", ownerFQName: owner
            )
            #expect(parsed == nil)
            #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LIB-0003"])
        }
    }

    @Test func testByteAndShortSignaturesParseWithoutWarning() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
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
        let records = [
            MetadataRecord(kind: .property, mangledName: "_", fqName: "byte.x", typeSignature: "B"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "short.y", typeSignature: "S"),
        ]
        try MetadataEncoder().serializeCompactIndexedFixture(
            records, recordBodies: metadata.split(separator: "\n").dropFirst().map { Data($0.utf8) }
        ).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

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

            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
            #expect(warnings.isEmpty, "Expected Byte/Short signatures to parse without malformed-signature warnings: \(diagnostics.diagnostics.map(\.code))")
        }
    }
}
#endif
