#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

struct InlineExpansionTargetTests {
    @Test
    func resolvesSameNamedTargetsWithoutReadingUnselectedBodies() throws {
        let interner = StringInterner()
        let types = TypeSystem()
        let diagnostics = DiagnosticEngine()
        let local = SymbolID(rawValue: 1)
        let imported = SymbolID(rawValue: 2)
        let unavailable = SymbolID(rawValue: 3)
        let name = interner.intern("pick")
        let module = KIRModule(files: [], arena: KIRArena())
        _ = module.arena.appendDecl(.function(KIRFunction(
            symbol: local, name: name, params: [], returnType: types.unitType,
            body: [.returnUnit], isSuspend: false, isInline: true
        )))
        let store = ImportedInlineFunctionStore()
        var linkLookups: [String] = []
        store.bindParseContext(
            types: types, interner: interner, diagnostics: diagnostics,
            resolver: ImportedSymbolResolver(
                linkNameLookup: { name in
                    linkLookups.append(name)
                    return nil
                },
                fqNameLookup: { _ in nil }
            )
        )
        let missingPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        let contents = """
        version=2
        nameB64=\(Data("pick".utf8).base64EncodedString())
        params=0
        body:
        call calleeB64=\(Data("leaf".utf8).base64EncodedString()) linkB64=\(Data("libraryLeaf".utf8).base64EncodedString()) args=[] canThrow=false
        returnUnit
        """
        try withTemporaryFile(contents: contents, fileExtension: "kirbin") { path in
            store.register(.init(path: missingPath, signature: nil, name: name), for: local)
            store.register(.init(path: path, signature: nil, name: name), for: imported)
            store.register(.init(path: missingPath, signature: nil, name: name), for: unavailable)
            let index = InlineExpansionIndex(module: module, importedInlineFunctions: store)
            let byName = index.inlineFunctionsByName

            #expect(index.inlineTarget(callSymbol: nil, callee: name, inlineFunctionsByName: byName) == nil)
            #expect(index.inlineTarget(callSymbol: local, callee: name, inlineFunctionsByName: byName)?.body == [.returnUnit])
            #expect(store.functions.isEmpty)
            #expect(store.descriptors.count == 3)
            #expect(linkLookups.isEmpty)
            #expect(diagnostics.diagnostics.isEmpty)

            for _ in 0 ..< 2 {
                #expect(index.inlineTarget(callSymbol: imported, callee: name, inlineFunctionsByName: byName)?.symbol == imported)
            }
            #expect(linkLookups == ["libraryLeaf"])
            #expect(Set(store.functions.keys) == [imported])
            #expect(Set(store.descriptors.keys) == [local, unavailable])
            #expect(index.originalBodies[imported]?.symbol == imported)

            for _ in 0 ..< 2 {
                #expect(index.inlineTarget(callSymbol: unavailable, callee: name, inlineFunctionsByName: byName) == nil)
            }
            #expect(store.failedSymbols == [unavailable])
            #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-LIB-0002"])
            #expect(Set(index.inlineFunctionsByName[name] ?? []) == [local, imported])
            #expect(store.descriptors[local] != nil)
        }
    }
}
#endif
