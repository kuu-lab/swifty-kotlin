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
    func bundledNominalContractsRequireOrdinaryBundledSourceAuthority() throws {
        let inputs: [(String, String)] = [
            ("__bundled_java/nio/charset/Charset.kt", "package java.nio.charset\nclass Charset"),
            ("__bundled_kotlin/text/StringEncoding.kt", "package kotlin.text\ntypealias Charset = java.nio.charset.Charset\nobject Charsets"),
            ("__bundled_java/util/Locale.kt", "package java.util\nclass Locale"),
            ("__bundled_kotlin/collections/Set.kt", "package kotlin.collections\ninterface Set"),
            ("ordinary-name-row.kt", "package kotlin.random\nclass Random"),
            ("renamed-sequence.kt", "package kotlin.sequences\ninterface Sequence<out T>\nfun Sequence() = Unit"),
        ]
        for (origin, provenance, authorized): (SourceOrigin, JVMSourceProvenance?, Bool) in [
            (.bundledStdlib, nil, true), (.residualStdlib, nil, false),
            (.residualStdlib, .jdkPlatform, false), (.residualStdlib, .jdkStreamPlatform, false),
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
            // The separately swept JVM declarations do not acquire ordinary
            // bundled-source ownership from matching nominal names or filenames.
            let expected = ["kotlin.collections.Set",
                "java.nio.charset.Charset", "kotlin.text.Charset",
                "kotlin.text.Charsets", "java.util.Locale", "kotlin.random.Random", "kotlin.sequences.Sequence",
            ]
            #expect(scheduled == (authorized ? expected : ["kotlin.random.Random"]),
                    "\(origin), \(String(describing: provenance)): \(scheduled)")
        }
    }

    @Test(arguments: [false, true])
    func classOnlySweepRequiresActualNominalInsteadOfFactory(hasClass: Bool) throws {
        let catalog = try BundledStdlib.collectBundledStdlibSources(profile: .full)
        // The stream declaration is moving to the shared Native/Wasm
        // catalog. Require exactly one canonical source, never a fixture copy.
        let streamPaths: Set<String> = [
            "__bundled_native/ByteArrayInputStream.kt",
            "__bundled_java/io/ByteArrayInputStream.kt",
        ]
        let streamSources = catalog.filter { streamPaths.contains($0.path) }
        try #require(streamSources.count == 1)
        let streamSource = try #require(streamSources.first)
        let inputs = [
            ("__bundled_native/ClassLoader.kt", "java.lang", "ClassLoader"),
            (streamSource.path, "java.io", "ByteArrayInputStream"),
        ]
        let context = makeCompilationContext(inputs: inputs.map { $0.0 }, includeStdlib: false)
        for (file, _, _) in inputs {
            let source = try #require(catalog.first { $0.path == file })
            _ = context.sourceManager.addFile(path: file, contents: source.contents, origin: .bundledStdlib)
        }
        try runFrontend(context)
        let ast = try #require(context.ast)
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let interner = context.interner
        let scopes = phase.buildFileScopes(ast: ast, symbols: symbols, interner: interner)
        var rows: [(path: [InternedString], factory: SymbolID, nominal: SymbolID?, signature: FunctionSignature)] = []
        for (_, pkg, name) in inputs {
            let path = pkg.split(separator: ".").map { interner.intern(String($0)) } + [interner.intern(name)]
            let factory = symbols.define(
                kind: .function, name: interner.intern(name), fqName: path,
                declSite: nil, visibility: .public, flags: [.importedLibrary]
            )
            let signature = FunctionSignature(parameterTypes: [types.stringType], returnType: types.stringType)
            symbols.setFunctionSignature(signature, for: factory)
            let nominal = hasClass ? symbols.define(
                kind: .class, name: interner.intern(name), fqName: path,
                declSite: nil, visibility: .public, flags: [.importedLibrary]
            ) : nil
            rows.append((path, factory, nominal, signature))
        }
        var predeclared: [DeclID: SymbolID] = [:]
        phase.predeclareBundledEarlyHeaders(
            ast: ast, fileScopes: scopes, symbols: symbols, types: types,
            sourceManager: context.sourceManager, diagnostics: context.diagnostics,
            interner: interner, into: &predeclared
        )
        for row in rows {
            let nominal = try #require(symbols.lookupAll(fqName: row.path).first {
                symbols.symbol($0)?.kind == .class
            })
            #expect(nominal != row.factory)
            #expect(symbols.functionSignature(for: row.factory) == row.signature)
            if let existing = row.nominal {
                #expect(nominal == existing)
                #expect(!predeclared.values.contains(nominal))
            } else {
                #expect(predeclared.values.contains(nominal))
                #expect(symbols.symbol(nominal)?.declSite != nil)
            }
        }
    }

    @Test
    func sequenceEarlyNominalLeavesBinderAndIteratorToRealSourceHeader() throws {
        let source = try #require(BundledStdlib.collectBundledStdlibSources(profile: .full).first {
            $0.path == "__bundled_kotlin/sequences/Sequence.kt"
        })
        let renamed = "renamed-sequence-declaration.kt"
        let user = "sequence-consumer.kt"
        let context = makeCompilationContext(inputs: [renamed, user], includeStdlib: false)
        let sourceID = context.sourceManager.addFile(path: renamed, contents: source.contents, origin: .bundledStdlib)
        _ = context.sourceManager.addFile(path: user, contents: Data("""
        fun <T> explicit(sequence: Sequence<T>): Iterator<T> = sequence.iterator()
        fun <T> Sequence<T>.implicit(): Iterator<T> = iterator()
        """.utf8))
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
        let package = ["kotlin", "sequences"].map(context.interner.intern)
        let fqName = package + [context.interner.intern("Sequence")]
        let iteratorFQName = fqName + [context.interner.intern("iterator")]
        let owner = try #require(symbols.lookupNominal(fqName: fqName))
        #expect(symbols.symbol(owner)?.declSite?.start.file == sourceID)
        #expect(phase.registerSyntheticSequenceStub(packageFQName: package, symbols: symbols, types: types, interner: context.interner) == owner)
        #expect(types.nominalTypeParameterSymbols(for: owner).isEmpty)
        #expect(symbols.lookupAll(fqName: iteratorFQName).isEmpty)

        try SemaPhase().run(context)
        try #require(!context.diagnostics.hasError, "\(context.errorDiagnostics)")
        let sema = try #require(context.sema)
        let declared = try #require(sema.symbols.lookupNominal(fqName: fqName))
        #expect(sema.symbols.symbol(declared)?.declSite?.start.file == sourceID)
        let binders = sema.types.nominalTypeParameterSymbols(for: declared)
        try #require(binders.count == 1)
        #expect(sema.symbols.symbol(binders[0])?.declSite?.start.file == sourceID)
        #expect(sema.types.nominalTypeParameterVariances(for: declared) == [.out])
        let iterators = sema.symbols.lookupAll(fqName: iteratorFQName)
        try #require(iterators.count == 1)
        let iterator = iterators[0]
        #expect(sema.symbols.symbol(iterator)?.declSite?.start.file == sourceID)
        #expect(sema.symbols.nominalLayout(for: declared)?.vtableSlots[iterator] == 0)
        #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == iterator }.count == 2)
    }

    @Test
    func leanOwnerPlanUsesAuthoredNominalDeclarationsInRowAndFileOrder() throws {
        let names = ["HashSet", "LinkedHashSet", "MutableSet", "Set"]
        let pkg = ["kotlin", "collections"]
        let rows = [LeanBundledPredeclareRowInput(packageFQName: pkg, kind: .classOrInterface,
                                                  ownerNominals: names, bundledStdlibOnly: true)]
        func file(_ decls: [LeanBundledPredeclareDeclInput],
                  bundled: Bool = true, source: Bool = true, scope: Bool = true,
                  package: [String] = ["kotlin", "collections"]) -> LeanBundledPredeclareFileInput {
            .init(packageFQName: package, isBundledStdlib: bundled,
                  isBundledSource: source, hasFileScope: scope, decls: decls)
        }
        let set = LeanBundledPredeclareDeclInput(kind: .interface, name: "Set")
        let linked = LeanBundledPredeclareDeclInput(kind: .class, name: "LinkedHashSet")
        let files = [
            file([set, linked, set]),
            file([.init(kind: .object, name: "Set")]),
            file([set], bundled: false, source: false),
            file([set], source: false),
            file([set], scope: false),
            file([set], package: ["other"]),
            file([.init(kind: .interface, name: "Other")]),
            file([set]),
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

    @Test(arguments: [false, true])
    func bundledAuthoredContractsKeepGroupedAndCachedQueriesAndArrayShells(cached: Bool) throws {
        let inputs = [
            ("renamed-comparator.kt", "package kotlin\ninterface Comparator\nclass ComparatorSibling"),
            ("renamed-array.kt", "package kotlin\nclass Array<T>\nclass BooleanArray\nclass ArraySibling"),
            ("renamed-charset.kt", "package java.nio.charset\nclass Charset"),
            ("renamed-alias.kt", "package kotlin.text\ntypealias Charset = java.nio.charset.Charset"),
            ("renamed-charsets.kt", "package kotlin.text\nobject Charsets\nclass CharsetSibling"),
            ("renamed-locale.kt", "package java.util\nclass Locale"),
            ("renamed-time.kt", "package kotlin.time\nannotation class ExperimentalTime"),
            ("__bundled_kotlin/ArrayIntrinsics.kt", "package kotlin\nfun Array() = 1\nclass WrongArraySibling"),
            ("__bundled_java/nio/charset/Charset.kt", "package java.nio.charset\nobject Charset\nclass WrongCharsetSibling"),
            ("__bundled_java/util/Locale.kt", "package wrong\nclass Locale\nclass WrongLocaleSibling"),
        ]
        let context = makeCompilationContext(inputs: inputs.map(\.0), includeStdlib: false)
        for (path, source) in inputs {
            _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8), origin: .bundledStdlib)
        }
        try runFrontend(context)
        let ast = try #require(context.ast)
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let scopes = phase.buildFileScopes(ast: ast, symbols: symbols, interner: context.interner)
        var existing: [String: SymbolID] = [:]
        if cached {
            for (fq, kind): ([String], SymbolKind) in [
                (["kotlin", "Comparator"], .interface),
                (["kotlin", "Array"], .class),
                (["java", "nio", "charset", "Charset"], .class),
                (["java", "util", "Locale"], .class),
            ] {
                let path = fq.map(context.interner.intern)
                let id = symbols.define(kind: kind, name: path.last!, fqName: path,
                                        declSite: nil, visibility: .public, flags: [.synthetic])
                existing[fq.joined(separator: ".")] = id
            }
        }
        var predeclared: [DeclID: SymbolID] = [:]
        phase.predeclareBundledEarlyHeaders(ast: ast, fileScopes: scopes, symbols: symbols, types: types,
                                            sourceManager: context.sourceManager, diagnostics: context.diagnostics,
                                            interner: context.interner, into: &predeclared)
        let scheduled = predeclared.values.sorted { $0.rawValue < $1.rawValue }.compactMap { id in
            symbols.symbol(id)?.fqName.map(context.interner.resolve).joined(separator: ".")
        }
        if cached {
            #expect(scheduled == ["kotlin.time.ExperimentalTime"])
            for (fq, id) in existing {
                #expect(symbols.lookup(fqName: fq.split(separator: ".").map { context.interner.intern(String($0)) }) == id)
            }
        } else {
            // Charset remains one grouped sweep, including its alias and
            // object even if those declarations live in separate files.
            #expect(scheduled == [
                "kotlin.Comparator", "kotlin.ComparatorSibling", "kotlin.Array",
                "kotlin.BooleanArray", "kotlin.ArraySibling", "java.nio.charset.Charset",
                "kotlin.text.Charset", "kotlin.text.Charsets", "kotlin.text.CharsetSibling",
                "java.util.Locale", "kotlin.time.ExperimentalTime",
            ])
        }
        let array = try #require(symbols.lookup(fqName: ["kotlin", "Array"].map(context.interner.intern)))
        let parameters = types.nominalTypeParameterSymbols(for: array)
        #expect(parameters.count == 1)
        let parameter = try #require(parameters.first.flatMap(symbols.symbol))
        #expect(context.interner.resolve(parameter.name) == "T")
        for name in ["BooleanArray", "ByteArray", "CharArray", "DoubleArray", "FloatArray", "IntArray",
                     "LongArray", "ShortArray", "UByteArray", "UShortArray", "UIntArray", "ULongArray"] {
            let shell = try #require(symbols.lookup(fqName: ["kotlin", name].map(context.interner.intern)))
            #expect(types.nominalTypeParameterSymbols(for: shell).isEmpty)
        }
    }

    @Test
    func noStdlibArrayShellsRetainTheirOriginalOrderAndTypeParameter() throws {
        let path = "bare-array-shells.kt"
        let context = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = context.sourceManager.addFile(path: path, contents: Data("fun probe() {}".utf8))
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
        #expect(predeclared.isEmpty)
        let names = ["Array", "BooleanArray", "ByteArray", "CharArray", "DoubleArray", "FloatArray", "IntArray",
                     "LongArray", "ShortArray", "UByteArray", "UShortArray", "UIntArray", "ULongArray"]
        var ids: [SymbolID] = []
        for name in names {
            let id = try #require(symbols.lookup(fqName: ["kotlin", name].map(context.interner.intern)))
            let info = try #require(symbols.symbol(id))
            #expect(info.kind == .class && info.flags.contains(.synthetic))
            let params = types.nominalTypeParameterSymbols(for: id)
            if name == "Array" {
                let parameter = try #require(params.first.flatMap(symbols.symbol))
                #expect(params.count == 1 && context.interner.resolve(parameter.name) == "T")
            } else {
                #expect(params.isEmpty)
            }
            ids.append(id)
        }
        #expect(ids.map(\.rawValue) == ids.map(\.rawValue).sorted())
        #expect(Set(ids).count == names.count)
    }

    @Test
    func bundledHeaderCollectionPredeclaresSiblingWithoutInterningPartialFilenameCandidate() throws {
        let comparatorPath = "renamed-comparator.kt"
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
