#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ImportedProjectProviderTests {
    @Test func manifestRequiresCurrentOrdinaryProjectWriterIdentity() throws {
        let current: [String: Any] = [
            "formatVersion": 2, "moduleName": "Provider", "sourceVarargStorageABI": "array-v1",
            "metadata": "metadata.bin"
        ]
        func classify(_ manifest: [String: Any]) throws -> Bool {
            try JSONDecoder().decode(LibraryManifest.self, from: JSONSerialization.data(withJSONObject: manifest))
                .isCurrentProjectArtifact
        }
        #expect(try classify(current))
        for kind in ["stdlib" as Any, "unknown", 42, NSNull()] {
            var altered = current
            altered["libraryKind"] = kind
            #expect(try !classify(altered))
        }
        for key in ["moduleName", "formatVersion", "sourceVarargStorageABI"] {
            var altered = current
            altered.removeValue(forKey: key)
            #expect(try !classify(altered))
        }
        var altered = current
        altered["moduleName"] = ""
        #expect(try !classify(altered))
        altered = current
        altered["sourceVarargStorageABI"] = "unknown"
        #expect(try !classify(altered))
    }

    @Test(arguments: [false, true])
    func chosenCompactLibraryProviderIsIndependentOfPathAndShadowedModule(reverseOrder: Bool) throws {
        try #require(loadBundledLeanRuntime())
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        func library(_ path: String, module: String, name: String, kind: String? = nil) throws -> URL {
            let artifact = dir.appendingPathComponent(path).appendingPathExtension("kklib")
            try fm.createDirectory(at: artifact, withIntermediateDirectories: true)
            var manifest: [String: Any] = [
                "formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": module,
                "metadata": "metadata.bin"
            ]
            if let kind { manifest["libraryKind"] = kind }
            try JSONSerialization.data(withJSONObject: manifest).write(to: artifact.appendingPathComponent("manifest.json"))
            try MetadataEncoder().serializeCompactIndexed([
                MetadataRecord(kind: .class, fqName: "provider.\(name)"),
                MetadataRecord(kind: .property, fqName: "provider.\(name).value", typeSignature: "I"),
            ]).write(to: artifact.appendingPathComponent("metadata.bin"))
            return artifact
        }
        let first = try library("renamed-unrelated-filename", module: "First", name: "Owner")
        let second = try library("another-unrelated-filename", module: "Second", name: "Owner")
        let stdlib = try library("not-designated-as-stdlib", module: "Stdlib", name: "StdlibOwner", kind: "stdlib")
        let unknown = try library("unknown", module: "Unknown", name: "UnknownOwner", kind: "unknown")
        let paths = (reverseOrder ? [second, first] : [first, second]) + [stdlib, unknown]
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: paths.map(\.path))
            let symbols = SymbolTable()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: TypeSystem(), diagnostics: ctx.diagnostics,
                interner: ctx.interner, importedInlineFunctions: ImportedInlineFunctionStore()
            )
            let expected = ctx.interner.intern(reverseOrder ? "Second" : "First")
            let owner = try #require(symbols.lookup(fqName: ["provider", "Owner"].map(ctx.interner.intern)))
            let property = try #require(symbols.lookup(fqName: ["provider", "Owner", "value"].map(ctx.interner.intern)))
            #expect(symbols.importedProjectProvider(for: owner) == expected)
            #expect(symbols.importedProjectProvider(for: property) == expected)
            #expect(symbols.importedProjectProvider(for: SyntheticSymbolScheme.propertyGetterAccessorSymbol(for: property)) == expected)
            for name in ["StdlibOwner", "UnknownOwner"] {
                let other = try #require(symbols.lookup(fqName: ["provider", name].map(ctx.interner.intern)))
                #expect(symbols.importedProjectProvider(for: other) == nil)
            }
        }
    }

    @Test func officialKlibNeverConfersProjectProviderAuthority() throws {
        try #require(loadBundledLeanRuntime())
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/CallableSignatures/callables.klib")
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [fixture.path])
            let symbols = SymbolTable()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: TypeSystem(), diagnostics: ctx.diagnostics,
                interner: ctx.interner, importedInlineFunctions: ImportedInlineFunctionStore()
            )
            for name in [["klibcallables", "Box"], ["klibcallables", "Box", "get"]] {
                let imported = try #require(symbols.lookup(fqName: name.map(ctx.interner.intern)))
                #expect(symbols.symbol(imported)?.flags.contains(.importedLibrary) == true)
                #expect(symbols.importedProjectProvider(for: imported) == nil)
            }
        }
    }

    @Test func workerCopiesOnlyRegisteredImportedProviderAuthority() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let module = interner.intern("Project")
        let real = symbols.define(kind: .property, name: interner.intern("value"),
                                  fqName: [interner.intern("value")], declSite: nil,
                                  visibility: .public, flags: [.synthetic, .importedLibrary])
        symbols.setModuleFQN(module, for: real)
        symbols.markImportedProjectProvider(module, for: real)
        let unrelated = symbols.define(kind: .property, name: interner.intern("unrelated"),
                                       fqName: [interner.intern("unrelated")], declSite: nil,
                                       visibility: .public, flags: [.synthetic])
        symbols.setModuleFQN(module, for: unrelated)
        let worker = symbols.makeSemaWorkerSymbols()
        #expect(worker.importedProjectProvider(for: real) == module)
        #expect(worker.importedProjectProvider(for: unrelated) == nil)
        worker.removeFlags(.importedLibrary, for: real)
        #expect(worker.importedProjectProvider(for: real) == nil)
        #expect(symbols.importedProjectProvider(for: real) == module)
    }
}
#endif
