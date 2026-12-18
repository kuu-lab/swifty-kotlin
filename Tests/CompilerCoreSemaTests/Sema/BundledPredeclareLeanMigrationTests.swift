#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BundledPredeclareLeanMigrationTests {

    @Test
    func bundledHeaderCollectionPredeclaresSiblingAndInternsPartialBasenameCandidate() throws {
        let comparatorPath = "__bundled_kotlin/Comparator.kt"
        let partialSetPath = "__bundled_kotlin/collections/Set.kt"
        let consumerPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(
            inputs: [comparatorPath, partialSetPath, consumerPath],
            includeStdlib: false
        )
        _ = context.sourceManager.addFile(
            path: comparatorPath,
            contents: Data("package kotlin\ninterface Comparator\nclass EarlySibling\n".utf8),
            origin: .bundledStdlib
        )
        _ = context.sourceManager.addFile(
            path: partialSetPath,
            contents: Data("package kotlin.collections\nclass Different\n".utf8),
            origin: .bundledStdlib
        )
        _ = context.sourceManager.addFile(
            path: consumerPath,
            contents: Data("package client\nimport kotlin.Comparator\nclass Consumer : Comparator\n".utf8)
        )

        try runFrontend(context)
        let ast = try #require(context.ast)
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let fileScopes = phase.buildFileScopes(ast: ast, symbols: symbols, interner: context.interner)
        var predeclared: [DeclID: SymbolID] = [:]

        phase.predeclareBundledEarlyHeaders(
            ast: ast,
            fileScopes: fileScopes,
            symbols: symbols,
            types: types,
            sourceManager: context.sourceManager,
            diagnostics: context.diagnostics,
            interner: context.interner,
            into: &predeclared
        )

        let comparatorFileID = try #require(context.sourceManager.fileID(forPath: comparatorPath))
        let partialSetFileID = try #require(context.sourceManager.fileID(forPath: partialSetPath))
        let comparatorFile = try #require(ast.sortedFiles.first { $0.fileID == comparatorFileID })
        let partialSetFile = try #require(ast.sortedFiles.first { $0.fileID == partialSetFileID })
        #expect(context.sourceManager.origin(of: comparatorFile.fileID) == .bundledStdlib)
        #expect(context.sourceManager.origin(of: partialSetFile.fileID) == .bundledStdlib)

        let comparatorName = context.interner.intern("Comparator")
        let siblingName = context.interner.intern("EarlySibling")
        let comparatorDeclID = try #require(comparatorFile.topLevelDecls.first { declID in
            guard let decl = ast.arena.decl(declID) else { return false }
            return phase.topLevelDeclarationDescriptor(for: decl)?.name == comparatorName
        })
        let siblingDeclID = try #require(comparatorFile.topLevelDecls.first { declID in
            guard let decl = ast.arena.decl(declID) else { return false }
            return phase.topLevelDeclarationDescriptor(for: decl)?.name == siblingName
        })
        #expect(predeclared[comparatorDeclID] != nil)
        #expect(predeclared[siblingDeclID] != nil)

        let partialNominalDeclID = try #require(partialSetFile.topLevelDecls.first)
        #expect(predeclared[partialNominalDeclID] == nil)

        let internedNames = context.interner.snapshotValues()
        let setIndex = try #require(internedNames.firstIndex(of: "Set"))
        let laterRowTargetIndex = try #require(internedNames.firstIndex(of: "Random"))
        #expect(setIndex < laterRowTargetIndex)

        try SemaPhase().run(context)
        let sema = try #require(context.sema)
        #expect(sema.symbols.lookup(fqName: ["kotlin", "EarlySibling"].map(context.interner.intern)) != nil)
        #expect(sema.symbols.lookup(fqName: ["client", "Consumer"].map(context.interner.intern)) != nil)
    }

    private func decl(
        _ kind: LeanBundledPredeclareDeclKind,
        _ name: String
    ) -> LeanBundledPredeclareDeclInput {
        LeanBundledPredeclareDeclInput(kind: kind, name: name)
    }

    private func basename(_ basename: String, _ nominal: String) -> LeanBundledPredeclareBasenameNominal {
        LeanBundledPredeclareBasenameNominal(basename: basename, nominal: nominal)
    }
}
#endif
