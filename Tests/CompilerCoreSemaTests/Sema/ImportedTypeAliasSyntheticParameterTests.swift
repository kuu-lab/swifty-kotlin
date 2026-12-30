#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportedTypeAliasSyntheticParameterTests {
    @Test(arguments: [false, true])
    func collectsUniqueSyntheticParametersAcrossNestedTypeShapes(useCache: Bool) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let target = TargetTriple.hostDefault()
        let manifest: [String: Any] = [
            "formatVersion": 2,
            "sourceVarargStorageABI": "array-v1",
            "moduleName": "AliasParameters",
            "kotlinLanguageVersion": "2.4.20",
            "compilerVersion": "0.1.0",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "metadata": "metadata.bin",
        ]
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: dir.appendingPathComponent("manifest.json"))

        // Context receivers, extension receiver, invariant/out/in/star arguments,
        // intersection parts, KClass argument, repeated and boundary T0 tokens.
        let records = [
            MetadataRecord(kind: .class, mangledName: "_", fqName: "aliasprobe.Container",
                           nominalTypeParameters: "T90:i,T91:i,T92:i,T93:i"),
            MetadataRecord(kind: .typeAlias, mangledName: "_", fqName: "aliasprobe.Combined",
                           typeSignature: "F2<C2<T3,T0>,RT2,Laliasprobe.Container<T5,O<T1>,N<T3>,*>;,X<T4&T1>,KC<T7>>"),
            MetadataRecord(kind: .typeAlias, mangledName: "_", fqName: "aliasprobe.Repeated",
                           typeSignature: "F1<T0,T0>"),
            MetadataRecord(kind: .typeAlias, mangledName: "_", fqName: "aliasprobe.Plain",
                           typeSignature: "I"),
        ]
        try MetadataEncoder().serializeCompactIndexed(records).write(
            to: dir.appendingPathComponent("metadata.bin"), options: .atomic
        )

        try withTemporaryFile(contents: "fun main() = 0") { source in
            let ctx = makeCompilationContext(inputs: [source], emit: .kirDump, searchPaths: [dir.path],
                                             includeStdlib: false)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let cache = useCache ? LibraryMetadataCache() : nil
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: ImportedInlineFunctionStore(), cache: cache
            )
            let base = DataFlowSemaPhase.syntheticTypeParameterBase
            for (name, expectedOffsets) in [
                ("Combined", [0, 1, 2, 3, 4, 5, 7]),
                ("Repeated", [0]),
                ("Plain", []),
            ] {
                let alias = try #require(symbols.lookup(fqName: ["aliasprobe", name].map(interner.intern)))
                #expect(symbols.typeAliasUnderlyingType(for: alias) != nil)
                #expect(symbols.typeAliasTypeParameters(for: alias).map(\.rawValue)
                    == expectedOffsets.map { base - Int32($0) })
            }
            #expect(!diagnostics.hasError)
            #expect(!diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0003" || $0.code == "KSWIFTK-LIB-0004" })
        }
    }
}
#endif
