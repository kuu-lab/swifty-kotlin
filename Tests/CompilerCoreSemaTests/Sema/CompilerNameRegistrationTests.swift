#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BundledPredeclarationTests {

    @Test
    func leanPredeclareReturnsRowsInInputOrder() throws {
        let rows = [
            LeanBundledPredeclareRowInput(shells: ["First", "Second"], firstShellTypeParameter: "T"),
            LeanBundledPredeclareRowInput(skipSweepIfDefined: ["kotlin", "Anchor"]),
        ]
        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: []))
        #expect(plan.count == 2)
        #expect(plan.map(\.hasSkipSweepQuery) == [false, true])
        #expect(plan.allSatisfy { $0.fileActions.isEmpty })
        #expect(plan.map(\.shellActions) == [
            [LeanBundledPredeclareShellAction(shellIndex: 0, hasTypeParameter: true),
             LeanBundledPredeclareShellAction(shellIndex: 1, hasTypeParameter: false)],
            [],
        ])
        #expect(LeanParser.bundledPredeclarePlan(rows: [], files: []) == [])
    }

    @Test
    func bundledFilenamePredeclarationRequiresAuthoredSourceAuthority() throws {
        let inputs: [(String, String)] = [
            ("__bundled_java/nio/charset/Charset.kt", "package java.nio.charset\nclass Charset"),
            ("__bundled_kotlin/text/StringEncoding.kt", "package kotlin.text\ntypealias Charset = java.nio.charset.Charset\nobject Charsets"),
            ("__bundled_java/util/Locale.kt", "package java.util\nclass Locale"),
            ("__bundled_kotlin/collections/Set.kt", "package kotlin.collections\ninterface Set"),
            ("ordinary-name-row.kt", "package kotlin.random\nclass Random"),
        ]
        for (origin, provenance, authorized): (SourceOrigin, JVMSourceProvenance?, Bool) in [
            (.bundledStdlib, nil, true), (.residualStdlib, nil, true),
            (.residualStdlib, .jdkPlatform, true), (.residualStdlib, .jdkStreamPlatform, true),
            (.user, nil, false), (.residualStdlib, .importedClassfile, false),
            (.residualStdlib, .importedProjection, false), (.residualStdlib, .pluginGenerated, false),
        ] {
            let context = makeCompilationContext(inputs: inputs.map(\.0), includeStdlib: false)
            for (path, source) in inputs {
                _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8),
                                                  origin: origin, jvmProvenance: provenance)
            }
            try runFrontend(context)
            let ast = try #require(context.ast)
            let phase = DataFlowSemaPhase()
            let symbols = SymbolTable()
            let types = TypeSystem()
            types.symbolTable = symbols
            let scopes = phase.buildFileScopes(ast: ast, symbols: symbols, interner: context.interner)
            var predeclared: [DeclID: SymbolID] = [:]
            phase.predeclareBundledEarlyHeaders(ast: ast, fileScopes: scopes, symbols: symbols, types: types,
                                                sourceManager: context.sourceManager, diagnostics: context.diagnostics,
                                                interner: context.interner, into: &predeclared)
            let scheduled = predeclared.values.sorted { $0.rawValue < $1.rawValue }.compactMap { id in
                symbols.symbol(id)?.fqName.map(context.interner.resolve).joined(separator: ".")
            }
            // The path rows retain their authored residual/JDK contract;
            // the Set row now belongs only to ordinary bundled source injection.
            let expected = (origin == .bundledStdlib ? ["kotlin.collections.Set"] : []) + [
                "java.nio.charset.Charset", "kotlin.text.Charset",
                "kotlin.text.Charsets", "java.util.Locale", "kotlin.random.Random",
            ]
            #expect(scheduled == (authorized ? expected : ["kotlin.random.Random"]),
                    "\(origin), \(String(describing: provenance)): \(scheduled)")
        }
    }

    @Test
    func leanOwnerPlanUsesAuthoredNominalDeclarationsInRowAndFileOrder() throws {
        let names = ["HashSet", "LinkedHashSet", "MutableSet", "Set"]
        let pkg = ["kotlin", "collections"]
        let rows = [LeanBundledPredeclareRowInput(packageFQName: pkg, kind: .classOrInterface,
                                                  ownerNominals: names, bundledStdlibOnly: true)]
        func file(_ path: String, _ decls: [LeanBundledPredeclareDeclInput],
                  bundled: Bool = true, source: Bool = true, scope: Bool = true,
                  package: [String] = ["kotlin", "collections"]) -> LeanBundledPredeclareFileInput {
            .init(packageFQName: package, path: path, isBundledStdlib: bundled,
                  isBundledSource: source, hasFileScope: scope, decls: decls)
        }
        let set = LeanBundledPredeclareDeclInput(kind: .interface, name: "Set")
        let linked = LeanBundledPredeclareDeclInput(kind: .class, name: "LinkedHashSet")
        let files = [
            file("renamed.kt", [set, linked, set]),
            file("Set.kt", [.init(kind: .object, name: "Set")]),
            file("Set.kt", [set], bundled: false, source: false),
            file("Set.kt", [set], source: false),
            file("Set.kt", [set], scope: false),
            file("Set.kt", [set], package: ["other"]),
            file("Set.kt", [.init(kind: .interface, name: "Other")]),
            file("another-renamed.kt", [set]),
        ]
        let plan = try #require(LeanParser.bundledPredeclarePlan(rows: rows, files: files))
        #expect(plan[0].fileActions == [
            .init(fileIndex: 0, ownerKind: .nominal, ownerNominalIndices: [1, 3]),
            .init(fileIndex: 7, ownerKind: .nominal, ownerNominalIndices: [3]),
        ])
    }

    @Test
    func bundledNominalOwnersRenameAndCachedOwnerLookups() throws {
        let inputs = [
            ("first-renamed.kt", "package kotlin.collections\ninterface Set\ninterface MutableSet\nclass EarlySibling", SourceOrigin.bundledStdlib),
            ("second-renamed.kt", "package kotlin.collections\ninterface Map\nclass CachedMapSibling", .bundledStdlib),
            ("Set.kt", "package kotlin.collections\nclass Different", .bundledStdlib),
            ("MutableMap.kt", "package kotlin.collections\ninterface MutableMap", .residualStdlib),
            ("HashSet.kt", "package kotlin.collections\nclass HashSet", .user),
            ("LinkedHashSet.kt", "package kotlin.collections\nclass LinkedHashSet", .residualStdlib),
        ]
        let context = makeCompilationContext(inputs: inputs.map(\.0), includeStdlib: false)
        for (path, source, origin) in inputs {
            _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: origin,
                jvmProvenance: path == "LinkedHashSet.kt" ? .pluginGenerated : nil)
        }
        try runFrontend(context)
        let ast = try #require(context.ast)
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let scopes = phase.buildFileScopes(ast: ast, symbols: symbols, interner: context.interner)
        for name in ["Set", "Map"] {
            let fqName = ["kotlin", "collections", name].map(context.interner.intern)
            _ = symbols.define(kind: .interface, name: fqName[2], fqName: fqName,
                               declSite: nil, visibility: .public, flags: [.synthetic])
        }
        var predeclared: [DeclID: SymbolID] = [:]
        phase.predeclareBundledEarlyHeaders(ast: ast, fileScopes: scopes, symbols: symbols, types: types,
                                            sourceManager: context.sourceManager, diagnostics: context.diagnostics,
                                            interner: context.interner, into: &predeclared)
        let names = Set(predeclared.values.compactMap { symbols.symbol($0).map { context.interner.resolve($0.name) } })
        // Only the file with an unowned matching declaration is swept, along
        // with its genuine sibling, even though another matching owner is cached.
        #expect(names == ["Set", "MutableSet", "EarlySibling"])
    }

    @Test
    func bundledHeaderCollectionPredeclaresSiblingWithoutInterningPartialFilenameCandidate() throws {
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
        // A basename alone no longer reserves an otherwise absent compiler name.
        #expect(!internedNames.contains("Set"))
        #expect(internedNames.contains("Random"))

        try SemaPhase().run(context)
        let sema = try #require(context.sema)
        #expect(sema.symbols.lookup(fqName: ["kotlin", "EarlySibling"].map(context.interner.intern)) != nil)
        #expect(sema.symbols.lookup(fqName: ["client", "Consumer"].map(context.interner.intern)) != nil)
    }

}
#endif

@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

private final class CapturedCompilerNameIDs: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [[InternedString]] = []

    func append(_ ids: [InternedString]) {
        lock.lock()
        defer { lock.unlock() }
        values.append(ids)
    }

    func snapshot() -> [[InternedString]] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

@Suite
struct KnownCompilerNamesCacheTests {
    @Test func preservesExistingIDsAndRegistrationOrder() {
        let interner = StringInterner()
        #expect(interner.snapshotValues().isEmpty)
        let userName = interner.intern("userName")
        let existingList = interner.intern("List")
        let initialNames = interner.snapshotValues()

        let first = KnownCompilerNames(interner: interner)
        let registeredNames = interner.snapshotValues()
        let laterName = interner.intern("laterName")
        let second = KnownCompilerNames(interner: interner)

        #expect(first.list == existingList)
        #expect(second.list == existingList)
        #expect(first.kotlinCollectionsListFQName == second.kotlinCollectionsListFQName)
        #expect(first.atomicScalarFactoryFQNames == second.atomicScalarFactoryFQNames)
        #expect(registeredNames[Int(userName.rawValue)] == initialNames[Int(userName.rawValue)])
        #expect(Int(laterName.rawValue) == registeredNames.count)
        #expect(interner.snapshotValues() == registeredNames + ["laterName"])
    }

    @Test func keepsIndependentInternerIDsSeparate() {
        let firstInterner = StringInterner()
        firstInterner.preload(["kotlin", "collections", "List"])
        let secondInterner = StringInterner()
        secondInterner.preload(["unrelated"])

        let first = KnownCompilerNames(interner: firstInterner)
        let second = KnownCompilerNames(interner: secondInterner)
        let firstAgain = KnownCompilerNames(interner: firstInterner)

        #expect(first.list != second.list)
        #expect(firstAgain.list == first.list)
        #expect(first.kotlinCollectionsListFQName.map(firstInterner.resolve) == ["kotlin", "collections", "List"])
        #expect(second.kotlinCollectionsListFQName.map(secondInterner.resolve) == ["kotlin", "collections", "List"])
        #expect(firstAgain.atomicScalarFactoryFQNames == first.atomicScalarFactoryFQNames)
    }

    @Test func concurrentFirstAccessCoexistsWithInterning() throws {
        let interner = StringInterner()
        let group = DispatchGroup()
        let captured = CapturedCompilerNameIDs()

        for index in 0 ..< 16 {
            group.enter()
            DispatchQueue.global().async {
                defer { group.leave() }
                let custom = interner.intern("custom_\(index)")
                let names = KnownCompilerNames(interner: interner)
                captured.append([names.byte, names.main] + names.kotlinCollectionsListFQName + [custom])
            }
        }

        try #require(group.wait(timeout: .now() + .seconds(60)) == .success)
        let results = captured.snapshot()
        #expect(results.count == 16)
        for ids in results {
            #expect(ids.prefix(5).map(interner.resolve) == ["Byte", "main", "kotlin", "collections", "List"])
        }
        #expect(Set(results.compactMap(\.last).map(interner.resolve)) == Set((0 ..< 16).map { "custom_\($0)" }))
    }
}
