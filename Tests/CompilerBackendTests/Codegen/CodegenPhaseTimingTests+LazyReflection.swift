@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension CodegenPhaseTimingTests {
    @Test(arguments: [false, true])
    func metadataRecordProjectionRetainsSortedOverloadsAndCount(runtimeReflectionOnly: Bool) {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        func define(_ path: [String], arity: Int, flags: SymbolFlags = []) -> SymbolID {
            let fqName = path.map(interner.intern)
            let symbol = symbols.define(kind: .function, name: fqName.last!, fqName: fqName,
                                        declSite: nil, visibility: .public, flags: flags)
            symbols.setFunctionSignature(FunctionSignature(
                parameterTypes: Array(repeating: types.intType, count: arity), returnType: types.intType
            ), for: symbol)
            return symbol
        }
        _ = define(["z"], arity: 0)
        _ = define(["a", "nested"], arity: 1)
        let first = define(["a"], arity: 2)
        let second = define(["a"], arity: 3)
        _ = define(["excluded"], arity: 4, flags: [.synthetic])
        #expect(first != second)
        let records = MetadataEncoder().buildRecords(
            symbols: symbols, types: types, moduleName: "Projection",
            interner: interner, functionLinkNames: [:], includeSynthetic: false,
            runtimeReflectionOnly: runtimeReflectionOnly
        )
        #expect(records.map(\.fqName) == ["a", "a", "z", "a.nested"])
        #expect(records.map(\.arity) == [2, 3, 0, 1])
    }

    @Test
    func reflectionProjectionOmitsRecordsAlreadyEmbeddedByImportedArtifacts() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let name = interner.intern("ArtifactType")
        _ = symbols.define(
            kind: .class,
            name: name,
            fqName: [interner.intern("library"), name],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary, .precomputedRuntimeReflection]
        )
        let encoder = MetadataEncoder()
        let projected = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Consumer",
            interner: interner,
            functionLinkNames: [:],
            runtimeReflectionOnly: true
        )
        let complete = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Consumer",
            interner: interner,
            functionLinkNames: [:]
        )
        #expect(!projected.contains { $0.fqName == "library.ArtifactType" })
        #expect(complete.contains { $0.fqName == "library.ArtifactType" })
    }

    @Test
    func reflectionProjectionOmitsPrecomputedStdlibSynthesis() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let name = interner.intern("SyntheticStub")
        _ = symbols.define(
            kind: .class,
            name: name,
            fqName: [interner.intern("kotlin"), name],
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .precomputedStdlibSynthetic]
        )
        let encoder = MetadataEncoder()
        let projected = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Consumer",
            interner: interner,
            functionLinkNames: [:],
            runtimeReflectionOnly: true
        )
        let complete = encoder.buildRecords(
            symbols: symbols,
            types: types,
            moduleName: "Consumer",
            interner: interner,
            functionLinkNames: [:]
        )
        #expect(!projected.contains { $0.fqName == "kotlin.SyntheticStub" })
        #expect(!complete.contains { $0.fqName == "kotlin.SyntheticStub" })
    }

    @Test func reflectionUsesUpdatedSignaturesAndLegacyFallback() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        func define(_ name: String, kind: SymbolKind = .function) -> SymbolID {
            symbols.define(
                kind: kind, name: interner.intern(name), fqName: [interner.intern(name)],
                declSite: nil, visibility: .public,
                flags: [.importedLibrary, .suspendFunction, .constructorVisibilityInherited]
            )
        }
        let indexed = define("indexed", kind: .constructor)
        let updated = define("updated")
        let legacy = define("legacy")
        let missing = define("missing")
        let property = define("property", kind: .property)
        for id in [indexed, updated, property] {
            symbols.setImportedMemberIndexShape(ImportedMemberIndexShape(arity: 2, receiverOwnerFQName: nil), for: id)
        }
        let signature = FunctionSignature(parameterTypes: [types.intType], returnType: types.intType)
        symbols.setFunctionSignature(signature, for: updated)
        var loaded: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader(alreadyLoaded: [updated]) { id in
            loaded.append(id)
            if id == legacy {
                symbols.setFunctionSignature(signature, for: id)
            }
        }
        let encoder = MetadataEncoder()
        let projected = [indexed, updated, legacy, missing, property].map { id in
            encoder.buildRuntimeReflectionRecord(
                for: symbols.symbol(id)!, symbols: symbols, interner: interner,
                inlineFunctionSymbols: [indexed, updated, missing, property]
            )
        }
        #expect(projected.map(\.arity) == [2, 1, 1, 0, 0])
        #expect(projected.map(\.isSuspend) == [true, false, false, false, false])
        #expect(projected.map(\.isInline) == [true, true, false, false, false])
        #expect(projected.map(\.constructorVisibilityInherited) == [true, false, false, false, false])
        #expect(loaded == [legacy, missing])
        let expected = [
            MetadataRecord(kind: .constructor, fqName: "indexed", arity: 2, isSuspend: true, isInline: true),
            MetadataRecord(kind: .function, fqName: "updated", arity: 1, isInline: true),
            MetadataRecord(kind: .function, fqName: "legacy", arity: 1),
            MetadataRecord(kind: .function, fqName: "missing"),
            MetadataRecord(kind: .property, fqName: "property"),
        ]
        #expect(RuntimeReflectionMetadataEmitter.serialize(projected) == RuntimeReflectionMetadataEmitter.serialize(expected))
    }

    @Test(arguments: [false, true])
    func indexedReflectionPreservesBytesWithoutLoadingCallables(includeNonPublic: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let records = [
            MetadataRecord(kind: .class, mangledName: "_owner", fqName: "lazy.Owner", arity: 0, isSuspend: false),
            MetadataRecord(kind: .class, visibility: .internal, mangledName: "_hidden", fqName: "lazy.Hidden", arity: 0, isSuspend: false),
            MetadataRecord(kind: .function, mangledName: "_suspend", fqName: "lazy.Owner.suspended", arity: 2, isSuspend: true, typeSignature: "SF2<I,I,I>"),
            MetadataRecord(kind: .function, mangledName: "_overload1", fqName: "lazy.overloaded", arity: 1, isSuspend: false, typeSignature: "F1<I,I>"),
            MetadataRecord(kind: .function, mangledName: "_overload2", fqName: "lazy.overloaded", arity: 2, isSuspend: false, typeSignature: "F2<I,I,I>"),
            MetadataRecord(kind: .constructor, mangledName: "_ctor", fqName: "lazy.Owner.<init>", arity: 1, isSuspend: false, typeSignature: "F1<I,Llazy.Owner;>"),
            MetadataRecord(kind: .function, mangledName: "_hiddenMember", fqName: "lazy.Hidden.member", arity: 1, isSuspend: false, typeSignature: "F1<I,I>"),
            MetadataRecord(kind: .function, visibility: .private, mangledName: "_private", fqName: "lazy.secret", arity: 0, isSuspend: false, typeSignature: "F0<I>"),
        ]
        let encoder = MetadataEncoder()
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"Lazy","metadata":"metadata.bin"}"#
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try encoder.serializeCompactIndexed(records)
            .write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: CompilerOptions(
                moduleName: "Consumer", inputs: [], outputPath: "unused", emit: .llvmIR,
                searchPaths: [directory.path], target: .hostDefault(), includeStdlib: false
            ),
            symbols: symbols, types: types, diagnostics: diagnostics, interner: interner,
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        // Compact-indexed imports initially register no shells. Reach each fixture
        // declaration through normal FQN lookup without asking for its body.
        #expect(work.importedBindings.isEmpty)
        for name in Set(records.map(\.fqName)).sorted() {
            let fQName = name.split(separator: ".").map { interner.intern(String($0)) }
            #expect(!symbols.lookupAll(fqName: fQName).isEmpty)
        }
        #expect(work.importedBindings.map {
            $0.record.fqName.map(interner.resolve).joined(separator: ".")
        }.contains("lazy.Owner"))
        for binding in work.importedBindings where binding.record.kind == .class {
            _ = symbols.nominalLayout(for: binding.symbol)
        }
        let callables = work.importedBindings.filter { $0.record.kind == .function || $0.record.kind == .constructor }
        try #require(callables.count == 6)
        #expect(callables.allSatisfy { !$0.isMaterialized })
        let projected = encoder.buildRecords(
            symbols: symbols, types: types, moduleName: "Consumer", interner: interner,
            functionLinkNames: [:], includeNonPublic: includeNonPublic, runtimeReflectionOnly: true
        )
        #expect(callables.allSatisfy { !$0.isMaterialized })
        #expect(!projected.contains { $0.kind == .function || $0.kind == .constructor })
        #expect(projected.contains { $0.fqName == "lazy.Owner" && $0.kind == .class })
        #expect(projected.contains { $0.fqName == "lazy.Hidden" } == includeNonPublic)
        for binding in callables {
            symbols.ensureLazyImportedMetadataLoaded(for: binding.symbol)
        }
        let loadedProjected = encoder.buildRecords(
            symbols: symbols, types: types, moduleName: "Consumer", interner: interner,
            functionLinkNames: [:], includeNonPublic: includeNonPublic, runtimeReflectionOnly: true
        )
        #expect(loadedProjected.contains { $0.fqName == "lazy.Owner.suspended" && $0.arity == 2 && $0.isSuspend })
        #expect(loadedProjected.filter { $0.fqName == "lazy.overloaded" }.map(\.arity).sorted() == [1, 2])
        #expect(loadedProjected.contains { $0.kind == .constructor && $0.arity == 1 })
        #expect(loadedProjected.contains { $0.fqName == "lazy.Hidden.member" } == includeNonPublic)
        #expect(loadedProjected.contains { $0.fqName == "lazy.secret" } == includeNonPublic)
        let full = encoder.buildRecords(
            symbols: symbols, types: types, moduleName: "Consumer", interner: interner,
            functionLinkNames: [:], includeNonPublic: includeNonPublic
        )
        #expect(RuntimeReflectionMetadataEmitter.serialize(loadedProjected) == RuntimeReflectionMetadataEmitter.serialize(full))
        #expect(!diagnostics.hasError)
    }

    @Test
    func importedNativeLibraryReflectionRecordsAreReusedByScope() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("objects"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("inline-kir"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let encoder = MetadataEncoder()
        let records = [
            MetadataRecord(kind: .class, mangledName: "_Public", fqName: "provider.Public", arity: 0, isSuspend: false),
            MetadataRecord(kind: .class, visibility: .internal, mangledName: "_Internal", fqName: "provider.Internal", arity: 0, isSuspend: false),
        ]
        try encoder.serializeCompactIndexed(records).write(
            to: directory.appendingPathComponent("metadata.bin"), options: .atomic
        )
        try BundledDeclarationIndex.precomputedMemberIndexData(records: records, interner: StringInterner())
            .write(to: directory.appendingPathComponent("bundled-members.bin"))
        try Data().write(to: directory.appendingPathComponent("objects/provider.o"))
        let manifest: [String: Any] = [
            "formatVersion": 2,
            "moduleName": "KSwiftKStdlib",
            "libraryKind": "stdlib",
            "stdlibManifestHash": BundledStdlib.manifestHash(),
            "kotlinLanguageVersion": "2.4.20",
            "target": "\(TargetTriple.hostDefault().arch)-\(TargetTriple.hostDefault().vendor)-\(TargetTriple.hostDefault().os)",
            "compilerVersion": CompilerBuildInfo.version,
            "sourceVarargStorageABI": "array-v1",
            "metadata": "metadata.bin",
            "bundledMemberIndex": "bundled-members.bin",
            "inlineKIRDir": "inline-kir",
            "objects": ["objects/provider.o"],
            "runtimeReflectionMetadataScope": "public"
        ]
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys])
            .write(to: directory.appendingPathComponent("manifest.json"))

        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        let diagnostics = DiagnosticEngine()
        let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: CompilerOptions(
                moduleName: "Consumer", inputs: [], outputPath: "unused", emit: .llvmIR,
                target: .hostDefault(), includeStdlib: false, stdlibLibraryPath: directory.path
            ),
            symbols: symbols, types: types, diagnostics: diagnostics, interner: interner,
            importedInlineFunctions: ImportedInlineFunctionStore()
        )
        _ = symbols.lookup(fqName: ["provider", "Public"].map { interner.intern($0) })
        _ = symbols.lookup(fqName: ["provider", "Internal"].map { interner.intern($0) })
        for binding in work.importedBindings where binding.record.kind == .class {
            _ = symbols.nominalLayout(for: binding.symbol)
        }
        let publicBinding = work.importedBindings.first {
            $0.record.fqName.map(interner.resolve).joined(separator: ".") == "provider.Public"
        }
        let internalBinding = work.importedBindings.first {
            $0.record.fqName.map(interner.resolve).joined(separator: ".") == "provider.Internal"
        }
        #expect(publicBinding?.record.visibility == .public)
        #expect(internalBinding?.record.visibility == .internal)
        if let publicBinding {
            #expect(symbols.hasImportedRuntimeReflectionMetadata(for: publicBinding.symbol))
        }
        if let internalBinding {
            #expect(symbols.symbol(internalBinding.symbol)?.visibility == .internal)
            #expect(!symbols.hasPendingImportedMetadata(for: internalBinding.symbol))
            #expect(!symbols.hasImportedRuntimeReflectionMetadata(for: internalBinding.symbol))
        }

        let publicOnly = encoder.buildRecords(
            symbols: symbols, types: types, moduleName: "Consumer", interner: interner,
            functionLinkNames: [:], runtimeReflectionOnly: true
        )
        #expect(!publicOnly.contains { $0.fqName == "provider.Public" })

        let withNonPublic = encoder.buildRecords(
            symbols: symbols, types: types, moduleName: "Consumer", interner: interner,
            functionLinkNames: [:], includeNonPublic: true, runtimeReflectionOnly: true
        )
        #expect(withNonPublic.map(\.fqName).contains("provider.Internal"))
        #expect(!withNonPublic.map(\.fqName).contains("provider.Public"))
        #expect(!diagnostics.hasError)
    }
}
