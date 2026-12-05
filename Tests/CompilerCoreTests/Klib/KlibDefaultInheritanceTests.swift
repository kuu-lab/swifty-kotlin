@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibDefaultInheritanceTests {
    @Test
    func traversesOrderedBranchesAndKeepsDirectDefaults() {
        let nodes = [
            node([1, 2]),
            node([3, 4]),
            node([5, 4]),
            node([0]),
            node(hasDefault: true),
            node([4], hasDefault: true),
            node([2, 1]),
            node([7]),
            node([9]),
            node([4], arity: nil),
        ]

        #expect(LeanParser.klibDefaultOwners(nodes: nodes, roots: [0, 6, 5, 7, 8, 9])
            == [4, 5, nil, nil, 4, nil])
    }

    @Test
    func validatesTheFirstProvidersKnownOwnerInRootOrder() {
        let nodes = [
            node([1, 4]),
            node(hasDefault: true, knownOwner: 3),
            node([1, 4]),
            node([4], flagCount: 2),
            node(hasDefault: true),
            node([6, 4]),
            node(hasDefault: true, knownOwner: 7),
            node(arity: nil),
        ]

        #expect(LeanParser.klibDefaultOwners(nodes: nodes, roots: [0, 3, 2, 5])
            == [nil, 4, 3, nil])
        #expect(LeanParser.klibDefaultOwners(nodes: nodes, roots: [3, 0, 2, 5])
            == [4, 3, 3, nil])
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
                emit: .kirDump, searchPaths: [fixture.path], target: defaultTargetTriple(), includeStdlib: false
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

    private func node(
        _ bases: [Int] = [], arity: Int? = 1, flagCount: Int = 1, hasDefault: Bool = false,
        knownOwner: Int? = nil
    ) -> LeanParser.KlibDefaultNode {
        LeanParser.KlibDefaultNode(
            arity: arity, flagCount: flagCount, hasDefault: hasDefault, knownOwner: knownOwner, bases: bases
        )
    }
}
