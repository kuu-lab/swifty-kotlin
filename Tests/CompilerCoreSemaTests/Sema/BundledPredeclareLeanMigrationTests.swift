#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BundledPredeclareLeanMigrationTests {
    @Test
    func staticSelectionPreservesRowOrderThenFileOrder() throws {
        let rows = [
            row(names: ["A", "B"]),
            row(names: ["B"]),
        ]
        let files = [
            file(decls: [decl(.class, "A")]),
            file(decls: [decl(.class, "B")]),
        ]

        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))

        #expect(plan.rows.count == 2)
        #expect(plan.rows[0].fileActions.map(\.fileIndex) == [0, 1])
        #expect(plan.rows[1].fileActions.map(\.fileIndex) == [1])
    }

    @Test
    func packageAndDeclarationKindRulesSelectOnlyMatchingNominals() throws {
        let rows = [
            row(
                packageFQName: ["kotlin"],
                kind: .classOrInterface,
                names: ["Type"]
            ),
        ]
        let files = [
            file(packageFQName: ["kotlin"], decls: [decl(.class, "Type")]),
            file(packageFQName: ["other"], decls: [decl(.class, "Type")]),
            file(packageFQName: ["kotlin"], decls: [decl(.object, "Type")]),
            file(packageFQName: ["kotlin"], decls: [decl(.interface, "Type")]),
            file(packageFQName: ["kotlin"], decls: [decl(.typeAlias, "Type")]),
        ]

        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))

        #expect(plan.rows[0].fileActions.map(\.fileIndex) == [0, 3])
        #expect(plan.rows[0].fileActions.allSatisfy { $0.ownerKind == .none })
    }

    @Test
    func pathBasenameBundledAndOwnerOverrideRulesSelectBundledNominal() throws {
        let rows = [
            row(
                packageFQName: ["kotlin", "collections"],
                kind: .classOrInterface,
                paths: ["__bundled_kotlin/collections/Set.kt"],
                basenameNominals: [basename("Set.kt", "Set")],
                bundledStdlibOnly: true
            ),
        ]
        let files = [
            file(
                packageFQName: ["kotlin", "collections"],
                path: "__bundled_kotlin/collections/Set.kt",
                isBundledStdlib: true,
                decls: [decl(.interface, "Set")]
            ),
            file(
                packageFQName: ["kotlin", "collections"],
                path: "__bundled_kotlin/collections/Set.kt",
                isBundledStdlib: false,
                decls: [decl(.interface, "Set")]
            ),
            file(
                packageFQName: ["kotlin", "collections"],
                path: "__bundled_kotlin/collections/Map.kt",
                isBundledStdlib: true,
                decls: [decl(.interface, "Set")]
            ),
            file(
                packageFQName: ["kotlin", "collections"],
                path: "__bundled_kotlin/collections/Set.kt",
                isBundledStdlib: true,
                decls: [decl(.interface, "Other")]
            ),
        ]

        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))

        #expect(plan.rows[0].fileActions == [
            LeanBundledPredeclareFileAction(fileIndex: 0, ownerKind: .basenameNominal, basenameNominalIndex: 0),
        ])
        #expect(plan.rows[0].basenameNominalInternActions == [
            LeanBundledPredeclareBasenameNominalInternAction(fileIndex: 0, basenameNominalIndex: 0),
            LeanBundledPredeclareBasenameNominalInternAction(fileIndex: 3, basenameNominalIndex: 0),
        ])
    }

    @Test
    func basenameInternSelectionPrecedesFileScopeAndDeclarationFiltering() throws {
        let rows = [
            row(
                kind: .interfaceOnly,
                paths: ["stdlib/Set.kt"],
                basenameNominals: [basename("Set.kt", "Set")]
            ),
        ]
        let files = [
            file(path: "stdlib/Set.kt", hasFileScope: false),
            file(path: "stdlib/Set.kt", decls: [decl(.class, "Set")]),
            file(path: "stdlib/Other.kt", decls: [decl(.interface, "Set")]),
        ]

        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))

        #expect(plan.rows[0].basenameNominalInternActions == [
            LeanBundledPredeclareBasenameNominalInternAction(fileIndex: 0, basenameNominalIndex: 0),
            LeanBundledPredeclareBasenameNominalInternAction(fileIndex: 1, basenameNominalIndex: 0),
        ])
        #expect(plan.rows[0].fileActions.isEmpty)
    }

    @Test
    func basenameLookupUsesLastNonemptyPathComponent() throws {
        let rows = [
            row(basenameNominals: [basename("Set.kt", "Set")]),
        ]
        let files = [
            file(path: "nested//Set.kt/", decls: [decl(.class, "Set")]),
        ]

        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))

        #expect(plan.rows[0].fileActions == [
            LeanBundledPredeclareFileAction(fileIndex: 0, ownerKind: .basenameNominal, basenameNominalIndex: 0),
        ])
    }

    @Test
    func emptyTargetsMatchPathRowsAndFileScopeIsRequired() throws {
        let rows = [row(paths: ["__bundled_java/util/Locale.kt"])]
        let files = [
            file(path: "__bundled_java/util/Locale.kt"),
            file(path: "__bundled_java/util/Locale.kt", hasFileScope: false),
            file(path: "user/Locale.kt"),
        ]

        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))

        #expect(plan.rows[0].fileActions == [
            LeanBundledPredeclareFileAction(fileIndex: 0, ownerKind: .none, basenameNominalIndex: nil),
        ])
    }

    @Test
    func skipAndShellActionsExposeTheirDistinctExecutionPositions() throws {
        let rows = [
            row(
                names: ["Comparator"],
                skipFileIfDefined: ["kotlin", "Comparator"]
            ),
            row(
                paths: ["missing/Locale.kt"],
                skipSweepIfDefined: ["java", "util", "Locale"],
                shells: ["Locale"]
            ),
            row(
                names: ["Array"],
                shells: ["Array", "IntArray"],
                firstShellTypeParameter: "T"
            ),
        ]
        let files = [
            file(decls: [decl(.interface, "Comparator")]),
            file(decls: [decl(.class, "Array")]),
        ]

        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))

        #expect(plan.rows[0].hasSkipSweepQuery == false)
        #expect(plan.rows[0].fileActions.first?.ownerKind == .skipFile)
        #expect(plan.rows[1].hasSkipSweepQuery == true)
        #expect(plan.rows[1].fileActions.isEmpty)
        #expect(plan.rows[1].shellActions == [
            LeanBundledPredeclareShellAction(shellIndex: 0, hasTypeParameter: false),
        ])
        #expect(plan.rows[2].shellActions == [
            LeanBundledPredeclareShellAction(shellIndex: 0, hasTypeParameter: true),
            LeanBundledPredeclareShellAction(shellIndex: 1, hasTypeParameter: false),
        ])
    }

    @Test
    func unicodeNamesCompareByExactUnicodeScalarText() throws {
        let rows = [
            row(packageFQName: ["kotlin", "日本語"], names: ["型🙂"]),
        ]
        let files = [
            file(packageFQName: ["kotlin", "日本語"], decls: [decl(.class, "型🙂")]),
            file(packageFQName: ["kotlin", "日本語"], decls: [decl(.class, "型🙃")]),
            file(packageFQName: ["kotlin", "別"], decls: [decl(.class, "型🙂")]),
        ]

        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))

        #expect(plan.rows[0].fileActions.map(\.fileIndex) == [0])
    }

    @Test
    func leanSelectionMatchesLegacyStaticRulesForFactMatrix() throws {
        for rowKind in [LeanBundledPredeclareRowKind.classOnly, .interfaceOnly, .classOrInterface, .any] {
            for declKind in [LeanBundledPredeclareDeclKind.class, .interface, .object, .typeAlias] {
                for samePackage in [false, true] {
                    for bundledPair in [(false, false), (true, false), (true, true)] {
                        let rows = [
                            row(
                                packageFQName: ["kotlin"],
                                kind: rowKind,
                                names: ["Type"],
                                bundledStdlibOnly: bundledPair.0
                            ),
                        ]
                        let files = [
                            file(
                                packageFQName: [samePackage ? "kotlin" : "other"],
                                isBundledStdlib: bundledPair.1,
                                decls: [decl(declKind, "Type")]
                            ),
                        ]
                        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))
                        #expect(plan.rows[0].fileActions.isEmpty == !legacyMatches(
                            rowKind: rowKind,
                            declKind: declKind,
                            samePackage: samePackage,
                            requiresBundled: bundledPair.0,
                            isBundled: bundledPair.1
                        ))
                    }
                }
            }
        }
    }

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

    private func legacyMatches(
        rowKind: LeanBundledPredeclareRowKind,
        declKind: LeanBundledPredeclareDeclKind,
        samePackage: Bool,
        requiresBundled: Bool,
        isBundled: Bool
    ) -> Bool {
        guard samePackage, !requiresBundled || isBundled else { return false }
        switch rowKind {
        case .classOnly: return declKind == .class
        case .interfaceOnly: return declKind == .interface
        case .classOrInterface: return declKind == .class || declKind == .interface
        case .any: return true
        }
    }

    private func row(
        packageFQName: [String] = [],
        kind: LeanBundledPredeclareRowKind = .any,
        names: [String] = [],
        paths: [String] = [],
        basenameNominals: [LeanBundledPredeclareBasenameNominal] = [],
        bundledStdlibOnly: Bool = false,
        skipFileIfDefined: [String] = [],
        skipSweepIfDefined: [String] = [],
        shells: [String] = [],
        firstShellTypeParameter: String? = nil
    ) -> LeanBundledPredeclareRowInput {
        LeanBundledPredeclareRowInput(
            packageFQName: packageFQName,
            kind: kind,
            names: names,
            paths: paths,
            basenameNominals: basenameNominals,
            bundledStdlibOnly: bundledStdlibOnly,
            skipFileIfDefined: skipFileIfDefined,
            skipSweepIfDefined: skipSweepIfDefined,
            shells: shells,
            firstShellTypeParameter: firstShellTypeParameter
        )
    }

    private func file(
        packageFQName: [String] = [],
        path: String = "",
        isBundledStdlib: Bool = false,
        hasFileScope: Bool = true,
        decls: [LeanBundledPredeclareDeclInput] = []
    ) -> LeanBundledPredeclareFileInput {
        LeanBundledPredeclareFileInput(
            packageFQName: packageFQName,
            path: path,
            isBundledStdlib: isBundledStdlib,
            hasFileScope: hasFileScope,
            decls: decls
        )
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
