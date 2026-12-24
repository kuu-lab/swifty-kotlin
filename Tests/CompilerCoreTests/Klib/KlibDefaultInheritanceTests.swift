@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibDefaultInheritanceTests {

    @Test
    func defaultOwnerTransportPreservesEmptyRootsAndMissingOwners() {
        #expect(LeanParser.klibDefaultOwners(nodes: [], roots: []).isEmpty)
        let nodes = [
            LeanParser.KlibDefaultNode(arity: 1, flagCount: 1, hasDefault: true, knownOwner: nil, bases: []),
            LeanParser.KlibDefaultNode(arity: 1, flagCount: 0, hasDefault: false, knownOwner: nil, bases: [0]),
            LeanParser.KlibDefaultNode(arity: nil, flagCount: 0, hasDefault: false, knownOwner: nil, bases: [])
        ]
        #expect(LeanParser.klibDefaultOwners(nodes: nodes, roots: [0, 1, 2]) == [nil, 0, nil])
    }

    @Test
    func importsSharedDefaultOwnerAcrossKlibFiles() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/Kotlin2_4_21/OverrideDiamond/diamond.klib")
        let interner = StringInterner()
        let symbols = SymbolTable()
        let diagnostics = DiagnosticEngine()
        let work = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: CompilerOptions(
                moduleName: "KlibDiamondConsumer", inputs: [], outputPath: "/tmp/unused-klib-diamond",
                emit: .kirDump, searchPaths: [fixture.path], target: .hostDefault(), includeStdlib: false
            ),
            symbols: symbols, types: TypeSystem(), diagnostics: diagnostics,
            interner: interner, importedInlineFunctions: ImportedInlineFunctionStore()
        )
        let imported = try #require(work.klibModules.first)
        #expect(imported.ir.fileCount == 2)
        #expect(!diagnostics.hasError)

        func score(in type: String) throws -> SymbolID {
            let name = ["klibdiamond", type, "score"].map { interner.intern($0) }
            return try #require(symbols.lookupAll(fqName: name).first)
        }
        let root = try score(in: "Root")
        #expect(symbols.functionSignature(for: root)?.valueParameterHasDefaultValues == [true, true])
        #expect(symbols.overrideDefaultsBaseSymbol(for: root) == nil)
        for type in ["Left", "Right", "Diamond"] {
            let symbol = try score(in: type)
            #expect(symbols.functionSignature(for: symbol)?.valueParameterHasDefaultValues == [true, true])
            #expect(symbols.overrideDefaultsBaseSymbol(for: symbol) == root)
        }
    }

}
