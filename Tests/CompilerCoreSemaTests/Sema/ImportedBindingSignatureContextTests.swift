#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportedBindingSignatureContextTests {
    @Test(arguments: [false, true])
    func importsCallableAndNominalSignaturesWithOrWithoutCache(useCache: Bool) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let target = TargetTriple.hostDefault()
        let manifest: [String: Any] = [
            "formatVersion": 2,
            "sourceVarargStorageABI": "array-v1",
            "moduleName": "SignatureContext",
            "kotlinLanguageVersion": "2.4.20",
            "compilerVersion": "0.1.0",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "metadata": "metadata.bin",
        ]
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: dir.appendingPathComponent("manifest.json"))
        let records = [
            MetadataRecord(kind: .function, mangledName: "_", fqName: "probe.f", typeSignature: "F0<I>", abiReturnTypeSignature: "B"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "probe.plain", typeSignature: "F0<I>"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "probe.member", typeSignature: "I",
                           propertyGetterExternalLinkName: "probe_get_member",
                           propertyGetterAbiReturnTypeSignature: "B"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "probe.ext", typeSignature: "I",
                           typeParameterUpperBoundsSignatures: [["I"]], callableTypeParameterSignatures: ["T42"],
                           propertyReceiverTypeSignature: "T42", propertyGetterExternalLinkName: "probe_get_ext",
                           propertyGetterAbiReturnTypeSignature: "B"),
            MetadataRecord(kind: .class, mangledName: "_", fqName: "probe.Box",
                           typeParameterUpperBoundsSignatures: [["I"]], nominalTypeParameters: "T43:o"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "probe.bad", typeSignature: "I",
                           propertyReceiverTypeSignature: "?", propertyGetterExternalLinkName: "probe_get_bad",
                           propertyGetterAbiReturnTypeSignature: "UNREACHED_SIGNATURE"),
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

            func imported(_ name: String) throws -> SymbolID {
                try #require(symbols.lookup(fqName: ["probe", name].map(interner.intern)))
            }
            let f = try imported("f")
            let plain = try imported("plain")
            #expect(symbols.functionSignature(for: f)?.returnType == types.intType)
            #expect(symbols.functionABIReturnType(for: f) == types.byteType)
            #expect(symbols.functionABIReturnType(for: plain) == nil)

            let member = try imported("member")
            let memberGetter = try #require(symbols.extensionPropertyGetterAccessor(for: member))
            #expect(symbols.functionABIReturnType(for: memberGetter) == types.byteType)
            let ext = try imported("ext")
            let extGetter = try #require(symbols.extensionPropertyGetterAccessor(for: ext))
            let signature = try #require(symbols.functionSignature(for: extGetter))
            #expect(signature.typeParameterSymbols.count == 1)
            #expect(signature.receiverType != nil)
            #expect(signature.typeParameterUpperBoundsList == [[types.intType]])
            #expect(symbols.functionABIReturnType(for: extGetter) == types.byteType)

            let box = try imported("Box")
            // Nominal bounds live in the compact body, not its registration shell.
            symbols.ensureLazyImportedMetadataLoaded(for: box)
            #expect(types.nominalTypeParameterSymbols(for: box).count == 1)
            #expect(types.nominalTypeParameterVariances(for: box) == [.out])
            #expect(types.nominalTypeParameterUpperBounds(for: box) == [[types.intType]])

            let bad = try imported("bad")
            #expect(symbols.extensionPropertyGetterAccessor(for: bad) == nil)
            let warnings = diagnostics.diagnostics.filter { $0.code == "KSWIFTK-LIB-0003" }
            #expect(warnings.contains { $0.message.contains("Malformed type signature") && $0.message.contains(": ? (") })
            #expect(!warnings.contains { $0.message.contains("UNREACHED_SIGNATURE") })
            #expect(!diagnostics.hasError)
        }
    }
}
#endif
