@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ImportedStdlibIndexMergeTests {
    @Test
    func precomputedStdlibSyntheticAnchorsRestoreTypeSystemLookups() throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let fixedPaths = [
            ["kotlin", "Any"], ["kotlin", "Annotation"], ["kotlin", "Comparable"],
            ["kotlin", "CharSequence"], ["kotlin", "String"], ["kotlin", "Char"],
            ["kotlin", "reflect", "KCallable"], ["kotlin", "reflect", "KFunction"],
            ["kotlin", "reflect", "KClass"],
        ]
        let functionPaths = (0 ... 22).flatMap { arity in
            [
                ["kotlin", "Function", "Function\(arity)"],
                ["kotlin", "coroutines", "SuspendFunction\(arity)"],
            ]
        }
        var symbolsByPath: [[String]: SymbolID] = [:]
        for path in fixedPaths + functionPaths {
            let name = interner.intern(path.last!)
            let symbol = symbols.define(
                kind: .interface,
                name: name,
                fqName: path.map { interner.intern($0) },
                declSite: nil,
                visibility: .public,
                flags: [.synthetic, .importedLibrary]
            )
            symbols.markImportedStdlibSymbol(symbol)
            symbolsByPath[path] = symbol
        }
        let opaqueHandlePaths = [["kotlinx", "cinterop", "Arena"], ["kotlinx", "cinterop", "MemScope"]]
        for path in opaqueHandlePaths {
            let owner = symbols.define(
                kind: .class,
                name: interner.intern(path.last!),
                fqName: path.map(interner.intern),
                declSite: nil,
                visibility: .public,
                flags: [.synthetic, .importedLibrary]
            )
            symbols.markImportedStdlibSymbol(owner)
            symbolsByPath[path] = owner
        }
        let unrelated = symbols.define(
            kind: .class,
            name: interner.intern("Arena"),
            fqName: ["user", "Arena"].map(interner.intern),
            declSite: nil,
            visibility: .public,
            flags: []
        )
        var loadedSymbols: [SymbolID] = []
        let importedSymbols = Set(symbolsByPath.values)
        symbols.setLazyImportedMetadataLoader(
            indexedNominals: importedSymbols,
            lazyShells: importedSymbols
        ) { symbol in
            loadedSymbols.append(symbol)
        }

        #expect(DataFlowSemaPhase().restorePrecomputedStdlibSyntheticTypeSymbols(
            symbols: symbols,
            types: types,
            interner: interner
        ))
        #expect(loadedSymbols.isEmpty)
        for path in opaqueHandlePaths {
            let owner = try #require(symbolsByPath[path])
            #expect(symbols.symbol(owner)?.flags.contains(.opaqueRuntimeHandle) == true)
        }
        #expect(symbols.symbol(unrelated)?.flags.contains(.opaqueRuntimeHandle) == false)
        #expect(types.anyClassSymbol == symbolsByPath[["kotlin", "Any"]])
        #expect(types.annotationInterfaceSymbol == symbolsByPath[["kotlin", "Annotation"]])
        #expect(types.comparableInterfaceSymbol == symbolsByPath[["kotlin", "Comparable"]])
        #expect(types.charSequenceInterfaceSymbol == symbolsByPath[["kotlin", "CharSequence"]])
        #expect(types.stringClassSymbol == symbolsByPath[["kotlin", "String"]])
        #expect(types.charClassSymbol == symbolsByPath[["kotlin", "Char"]])
        #expect(types.kCallableInterfaceSymbol == symbolsByPath[["kotlin", "reflect", "KCallable"]])
        #expect(types.kFunctionInterfaceSymbol == symbolsByPath[["kotlin", "reflect", "KFunction"]])
        #expect(types.kClassInterfaceSymbol == symbolsByPath[["kotlin", "reflect", "KClass"]])
        #expect(types.functionNInterfaceSymbols[22] == symbolsByPath[["kotlin", "Function", "Function22"]])
        #expect(types.suspendFunctionNInterfaceSymbols[22]
            == symbolsByPath[["kotlin", "coroutines", "SuspendFunction22"]])

        let any = try #require(symbolsByPath[["kotlin", "Any"]])
        _ = symbols.directSupertypes(for: any)
        #expect(loadedSymbols == [any])
    }

    @Test
    func syntheticBuiltinAnchorsUseTheCanonicalPackageAndUnitObject() throws {
        let phase = DataFlowSemaPhase()
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let kotlin = phase.ensurePackage(path: ["kotlin"], symbols: symbols, interner: interner)
        phase.registerSyntheticAnyStub(symbols: symbols, types: types, interner: interner, kotlinPkg: kotlin)
        let any = try #require(types.anyClassSymbol)
        #expect(symbols.symbol(any)?.fqName == kotlin + [interner.intern("Any")])
        phase.resolveNumberClassSymbol(symbols: symbols, types: types, interner: interner)
        let number = try #require(types.numberClassSymbol)
        #expect(symbols.symbol(number)?.fqName == kotlin + [interner.intern("Number")])
        #expect(symbols.directSupertypes(for: number) == [any])
        phase.resolveNumberClassSymbol(symbols: symbols, types: types, interner: interner)
        #expect(types.numberClassSymbol == number)

        phase.resolveUnitClassSymbol(symbols: symbols, types: types, interner: interner)
        #expect(types.unitClassSymbol == nil)
        let unitName = interner.intern("Unit")
        let unitPath = kotlin + [unitName]
        let factory = symbols.define(kind: .function, name: unitName, fqName: unitPath, declSite: nil, visibility: .public)
        phase.resolveUnitClassSymbol(symbols: symbols, types: types, interner: interner)
        #expect(types.unitClassSymbol == nil)
        let unit = symbols.define(kind: .object, name: unitName, fqName: unitPath, declSite: nil, visibility: .public)
        phase.resolveUnitClassSymbol(symbols: symbols, types: types, interner: interner)
        #expect(types.unitClassSymbol == unit)
        #expect(unit != factory)
    }

    @Test
    func precomputedMemberIndexContainsOnlyDeclaredOwners() throws {
        let interner = StringInterner()
        let records = [
            MetadataRecord(kind: .function, mangledName: "_map", fqName: "kotlin.collections.List.map", arity: 1),
            MetadataRecord(kind: .function, mangledName: "_iterableMap", fqName: "kotlin.collections.Iterable.map", arity: 2),
            MetadataRecord(kind: .function, mangledName: "_first0", fqName: "kotlin.collections.List.first", arity: 0),
            MetadataRecord(kind: .function, mangledName: "_first1", fqName: "kotlin.collections.List.first", arity: 1),
            MetadataRecord(
                kind: .function,
                mangledName: "_extension",
                fqName: "kotlin.collections.extension",
                arity: 2,
                receiverOwnerFQName: "kotlin.collections.List"
            ),
            MetadataRecord(kind: .constructor, mangledName: "_ctor", fqName: "demo.Widget.<init>", arity: 2),
        ]
        let data = BundledDeclarationIndex.precomputedMemberIndexData(records: records, interner: interner)
        let decoded = try #require(PrecomputedBundledMemberIndex(data: data, interner: interner))
        var index = BundledDeclarationIndex.empty
        index.insertImportedStdlibSymbols(
            keys: [],
            precomputedMemberIndex: decoded
        )

        let list = ["kotlin", "collections", "List"].map { interner.intern($0) }
        let iterable = ["kotlin", "collections", "Iterable"].map { interner.intern($0) }
        #expect(index.contains(owner: list, name: interner.intern("map"), arity: 1))
        #expect(!index.contains(owner: iterable, name: interner.intern("map"), arity: 1))
        #expect(index.contains(owner: iterable, name: interner.intern("map"), arity: 2))
        #expect(index.contains(owner: list, name: interner.intern("extension"), arity: 2))
        #expect(!index.contains(owner: iterable, name: interner.intern("extension"), arity: 2))
        #expect(index.contains(owner: list, name: interner.intern("first"), arity: 0))
        #expect(index.contains(owner: list, name: interner.intern("first"), arity: 1))
        #expect(!index.contains(owner: iterable, name: interner.intern("first"), arity: 1))
        #expect(!index.contains(owner: iterable, name: interner.intern("first"), arity: 0))
        #expect(index.contains(owner: [interner.intern("demo"), interner.intern("Widget")],
                               name: interner.intern("<init>"), arity: 2))
        #expect(index.contains(ownerFQName: list, name: interner.intern("map")))
        #expect(PrecomputedBundledMemberIndex(data: Data("invalid".utf8), interner: interner) == nil)
        var obsolete = data
        obsolete[4] = 1 // KKMI v1 may contain List/Iterable aliases.
        #expect(PrecomputedBundledMemberIndex(data: obsolete, interner: interner) == nil)
        let empty = PrecomputedBundledMemberIndex.encode(keys: [], interner: interner)
        var missingEntries = empty
        missingEntries[8] = 1
        #expect(PrecomputedBundledMemberIndex(data: missingEntries, interner: interner) == nil)
        var trailing = empty
        trailing.append(0)
        #expect(PrecomputedBundledMemberIndex(data: trailing, interner: interner) == nil)
    }

    @Test
    func precomputedMemberIndexUsesExactUTF8WireOrder() throws {
        let interner = StringInterner()
        // The two Unicode spellings compare equal as Swift Strings but must be
        // distinct byte-ordered Kotlin identifier components.
        let ordered: [([String], String, Int)] = [
            ([], "z", 0),
            (["a"], "e\u{301}", 1),
            (["a"], "e\u{301}", 2),
            (["a"], "é", 1),
            (["a", "b"], "a", 0),
            (["e\u{301}"], "a", 0),
            (["é"], "a", 0),
        ]
        let keys = Set(ordered.reversed().map { owner, name, arity in
            BundledMemberKey(ownerFQName: owner.map(interner.intern), name: interner.intern(name), arity: arity)
        })
        var expected = Data("KKMI".utf8)
        func append(_ value: UInt32) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { expected.append(contentsOf: $0) }
        }
        func appendName(_ value: String) {
            append(UInt32(value.utf8.count))
            expected.append(contentsOf: value.utf8)
        }
        append(2)
        append(UInt32(ordered.count))
        for (owner, name, arity) in ordered {
            append(UInt32(owner.count))
            for component in owner { appendName(component) }
            appendName(name)
            append(UInt32(arity))
        }
        let actual = PrecomputedBundledMemberIndex.encode(keys: keys, interner: interner)
        #expect(actual == expected)
        let decoded = try #require(PrecomputedBundledMemberIndex(data: actual, interner: interner))
        for key in keys {
            #expect(decoded.contains(owner: key.ownerFQName, name: key.name, arity: key.arity))
            #expect(decoded.contains(owner: key.ownerFQName, name: key.name))
        }
        #expect(!decoded.contains(owner: [interner.intern("a")], name: interner.intern("é"), arity: 2))
    }

    @Test
    func precomputedMemberIndexRepeatedComponentsBeyondMemoCapacity() throws {
        let interner = StringInterner()
        let owner = ["kotlin", "collections", "e\u{301}"]
        let names = (0..<4100).map { "member\(10_000 + $0)" }
        let keys = Set(names.reversed().map { name in
            BundledMemberKey(ownerFQName: owner.map(interner.intern), name: interner.intern(name), arity: 1)
        })

        // The fixed-width numeric suffixes are already in exact UTF-8 order.
        // Assemble the wire oracle without the production memo or sort.
        var expected = Data("KKMI".utf8)
        func append(_ value: UInt32) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { expected.append(contentsOf: $0) }
        }
        func appendName(_ value: String) {
            append(UInt32(value.utf8.count))
            expected.append(contentsOf: value.utf8)
        }
        append(2)
        append(UInt32(names.count))
        for name in names {
            append(UInt32(owner.count))
            for component in owner { appendName(component) }
            appendName(name)
            append(1)
        }
        #expect(PrecomputedBundledMemberIndex.encode(keys: keys, interner: interner) == expected)
    }

    @Test
    func constructorKeysPreserveArityAndDeferIndexedSignatures() throws {
        let libDir = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: libDir) }
        try """
        {"formatVersion":2, "sourceVarargStorageABI": "array-v1","moduleName":"ConstructorShapes","metadata":"metadata.bin"}
        """.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = [
            MetadataRecord(kind: .package, mangledName: "_", fqName: "demo"),
            MetadataRecord(kind: .class, mangledName: "_Widget", fqName: "demo.Widget"),
            MetadataRecord(kind: .constructor, mangledName: "_WidgetCtor", fqName: "demo.Widget.<init>",
                           arity: 2, typeSignature: "F2<I,I,U>", valueParameterHasDefaultValues: [true, false]),
        ]
        let encoder = MetadataEncoder()
        let metadata = encoder.serializeCompactIndexed(records)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        let ctx = makeCompilationContext(inputs: [], searchPaths: [libDir.path], includeStdlib: true)
        let symbols = SymbolTable()
        let types = TypeSystem()
        let phase = DataFlowSemaPhase()
        let work = phase.loadImportedLibrarySymbols(
            options: ctx.options, symbols: symbols, types: types, diagnostics: ctx.diagnostics,
            interner: ctx.interner, importedInlineFunctions: ImportedInlineFunctionStore()
        )
        // The compact provider registers a constructor shell on lookup.
        // Its signature must still remain deferred through index construction.
        let constructor = try #require(symbols.lookup(fqName: ["demo", "Widget", "<init>"].map(ctx.interner.intern)))
        let binding = try #require(work.importedBindings.first { $0.symbol == constructor })
        #expect(!binding.isMaterialized)
        #expect(symbols.importedMemberIndexShape(for: binding.symbol)?.arity == 2)
        let owner = ["demo", "Widget"].map { ctx.interner.intern($0) }
        let name = ctx.interner.intern("<init>")
        let index = phase.mergeImportedStdlibSymbolsIntoBundledIndex(
            bundledIndex: .empty, stdlibModuleName: ctx.interner.intern("ConstructorShapes"),
            symbols: symbols, types: types, interner: ctx.interner
        )
        #expect(index.contains(owner: owner, name: name, arity: 2))
        #expect(!binding.isMaterialized)
        let signature = try #require(symbols.functionSignature(for: binding.symbol))
        #expect(signature.parameterTypes == [types.intType, types.intType])
        #expect(signature.valueParameterHasDefaultValues == [true, false])
        #expect(binding.isMaterialized)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func nominalLookupRetriesMissesAfterLazyConstructorCreatesAReceiver() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let module = interner.intern("Stdlib")
        let package = ["kotlin", "collections"].map { interner.intern($0) }
        let receiverFQName = package + [interner.intern("LateReceiver")]
        func define(_ kind: SymbolKind, _ name: String) -> SymbolID {
            let name = interner.intern(name)
            let id = symbols.define(kind: kind, name: name, fqName: package + [name],
                                    declSite: nil, visibility: .public, flags: [.importedLibrary])
            return id
        }
        let before = define(.function, "before")
        let constructor = define(.constructor, "<init>")
        let after = define(.function, "after")
        // Module assignment can differ from definition order when an import
        // reuses existing symbols. The merge must retain the old scan order.
        for id in [after, before, constructor] {
            symbols.setModuleFQN(module, for: id)
        }
        for id in [before, after] {
            symbols.setImportedMemberIndexShape(
                ImportedMemberIndexShape(arity: 0, receiverOwnerFQName: receiverFQName), for: id
            )
        }
        var receiver: SymbolID?
        var loaded: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { id in
            loaded.append(id)
            if id == constructor {
                receiver = symbols.define(kind: .class, name: receiverFQName.last!, fqName: receiverFQName,
                                          declSite: nil, visibility: .public)
                symbols.setFunctionSignature(
                    FunctionSignature(parameterTypes: [], returnType: types.unitType), for: id
                )
            }
        }
        let index = DataFlowSemaPhase().mergeImportedStdlibSymbolsIntoBundledIndex(
            bundledIndex: .empty, stdlibModuleName: module,
            symbols: symbols, types: types, interner: interner
        )
        #expect(loaded == [constructor])
        symbols.setLazyImportedMetadataLoader(nil)
        #expect(receiver != nil)
        #expect(symbols.parentSymbol(for: before) == nil)
        #expect(symbols.parentSymbol(for: after) == receiver)
        #expect(index.contains(owner: receiverFQName, name: interner.intern("after"), arity: 0))
    }

    @Test(arguments: [SymbolKind.class, .interface, .object, .enumClass, .annotationClass])
    func lazyExtensionsKeepDispatchOwnersAndDoNotMaterialize(nominalKind: SymbolKind) {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let module = interner.intern("Stdlib")
        func define(_ kind: SymbolKind, _ path: [String]) -> SymbolID {
            let fqName = path.map { interner.intern($0) }
            return symbols.define(kind: kind, name: fqName.last!, fqName: fqName,
                                  declSite: nil, visibility: .public, flags: [.importedLibrary])
        }
        let receiverPath = ["kotlin", "collections", "Receiver"]
        let dispatchPath = ["kotlin", "collections", "Dispatch"]
        // Package records can share a nominal's FQName. They must not win
        // receiver lookup or hide the declaring owner of a member extension.
        _ = define(.package, receiverPath)
        let receiver = define(nominalKind, receiverPath)
        _ = define(.package, dispatchPath)
        let dispatch = define(nominalKind, dispatchPath)
        let package = define(.package, ["kotlin", "collections"])
        let topLevel = define(.function, ["kotlin", "collections", "touch"])
        let member = define(.function, dispatchPath + ["touch"])
        let regular = define(.function, ["kotlin", "collections", "plain"])
        let missingReceiver = define(.function, ["kotlin", "collections", "missing"])
        let receiverFQName = receiverPath.map { interner.intern($0) }
        for id in [topLevel, member] {
            symbols.setModuleFQN(module, for: id)
            symbols.setImportedMemberIndexShape(
                ImportedMemberIndexShape(arity: 1, receiverOwnerFQName: receiverFQName), for: id
            )
        }
        symbols.setParentSymbol(package, for: topLevel)
        symbols.setParentSymbol(dispatch, for: member)
        symbols.setParentSymbol(package, for: regular)
        symbols.setParentSymbol(package, for: missingReceiver)
        symbols.setModuleFQN(module, for: regular)
        symbols.setModuleFQN(module, for: missingReceiver)
        symbols.setImportedMemberIndexShape(
            ImportedMemberIndexShape(arity: 0, receiverOwnerFQName: nil), for: regular
        )
        symbols.setImportedMemberIndexShape(
            ImportedMemberIndexShape(arity: 0, receiverOwnerFQName: [interner.intern("Absent")]),
            for: missingReceiver
        )
        var loaded: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { loaded.append($0) }

        let index = DataFlowSemaPhase().mergeImportedStdlibSymbolsIntoBundledIndex(
            bundledIndex: .empty, stdlibModuleName: module,
            symbols: symbols, types: types, interner: interner
        )
        #expect(loaded.isEmpty)
        #expect(index.contains(owner: receiverFQName, name: interner.intern("touch"), arity: 1))
        #expect(index.contains(owner: [interner.intern("kotlin"), interner.intern("collections")],
                               name: interner.intern("plain"), arity: 0))
        // Parent queries themselves force metadata, so inspect them only
        // after proving the merge did not invoke the loader.
        symbols.setLazyImportedMetadataLoader(nil)
        #expect(symbols.parentSymbol(for: topLevel) == receiver)
        #expect(symbols.parentSymbol(for: member) == dispatch)
        #expect(symbols.parentSymbol(for: regular) == package)
        #expect(symbols.parentSymbol(for: missingReceiver) == package)
    }

    @Test
    func retainedOverlapsStillContributeKeysWithoutReparenting() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let module = interner.intern("Stdlib")
        let receiverFQName = ["kotlin", "collections", "Iterable"].map { interner.intern($0) }
        let receiver = symbols.define(kind: .interface, name: receiverFQName.last!, fqName: receiverFQName,
                                      declSite: nil, visibility: .public)
        let packageFQName = Array(receiverFQName.dropLast())
        let package = symbols.define(kind: .package, name: packageFQName.last!, fqName: packageFQName,
                                     declSite: nil, visibility: .public)
        var functions: [SymbolID] = []
        // Both overloads share the retained arity key.
        for _ in 0..<2 {
            let name = interner.intern("filter")
            let id = symbols.define(kind: .function, name: name, fqName: packageFQName + [name],
                                    declSite: nil, visibility: .public, flags: [.importedLibrary])
            symbols.setModuleFQN(module, for: id)
            symbols.setParentSymbol(package, for: id)
            symbols.setImportedMemberIndexShape(
                ImportedMemberIndexShape(arity: 1, receiverOwnerFQName: receiverFQName), for: id
            )
            functions.append(id)
        }
        var loaded: [SymbolID] = []
        symbols.setLazyImportedMetadataLoader { loaded.append($0) }
        let index = DataFlowSemaPhase().mergeImportedStdlibSymbolsIntoBundledIndex(
            bundledIndex: .empty, stdlibModuleName: module,
            symbols: symbols, types: types, interner: interner
        )
        #expect(loaded.isEmpty)
        #expect(index.contains(owner: receiverFQName, name: interner.intern("filter"), arity: 1))
        symbols.setLazyImportedMetadataLoader(nil)
        for id in functions {
            #expect(symbols.parentSymbol(for: id) == package)
            #expect(symbols.parentSymbol(for: id) != receiver)
        }
    }

    @Test
    func eagerMembersPreserveKeysAndExcludeOtherModulesAndLocalSymbols() {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let module = interner.intern("Stdlib")
        let ownerFQName = ["kotlin", "collections", "List"].map { interner.intern($0) }
        let owner = symbols.define(kind: .interface, name: ownerFQName.last!, fqName: ownerFQName,
                                   declSite: nil, visibility: .public)
        let receiverType = types.make(.classType(ClassType(classSymbol: owner)))
        let existing = BundledMemberKey(ownerFQName: [], name: interner.intern("existing"), arity: 0)
        var expected: [BundledMemberKey] = [existing]
        var extensionID: SymbolID?
        for (kind, name) in [(SymbolKind.function, "touch"), (.property, "size"),
                             (.field, "field"), (.constructor, "<init>")] {
            let name = interner.intern(name)
            let id = symbols.define(kind: kind, name: name, fqName: ownerFQName + [name],
                                    declSite: nil, visibility: .public, flags: [.importedLibrary])
            symbols.setModuleFQN(module, for: id)
            symbols.setParentSymbol(owner, for: id)
            if kind == .function || kind == .constructor {
                symbols.setFunctionSignature(
                    FunctionSignature(parameterTypes: [types.intType], returnType: types.unitType), for: id
                )
            }
            expected.append(BundledMemberKey(ownerFQName: ownerFQName, name: name,
                                             arity: kind == .function || kind == .constructor ? 1 : 0))
        }
        for (name, imported, owningModule) in [("extension", true, module),
                                              ("foreign", true, interner.intern("Other")),
                                              ("local", false, module)] {
            let name = interner.intern(name)
            let id = symbols.define(kind: .function, name: name,
                                    fqName: Array(ownerFQName.dropLast()) + [name], declSite: nil,
                                    visibility: .public, flags: imported ? [.importedLibrary] : [])
            symbols.setModuleFQN(owningModule, for: id)
            symbols.setFunctionSignature(
                FunctionSignature(receiverType: receiverType, parameterTypes: [], returnType: types.unitType),
                for: id
            )
            if name == interner.intern("extension") {
                extensionID = id
                expected.append(BundledMemberKey(ownerFQName: ownerFQName, name: name, arity: 0))
            }
        }
        let index = DataFlowSemaPhase().mergeImportedStdlibSymbolsIntoBundledIndex(
            bundledIndex: BundledDeclarationIndex(keys: [existing], nominalFQNames: [ownerFQName]),
            stdlibModuleName: module, symbols: symbols, types: types, interner: interner
        )
        for key in expected { #expect(index.contains(key)) }
        #expect(index.containsNominal(fqName: ownerFQName))
        #expect(symbols.parentSymbol(for: extensionID!) == owner)
        #expect(!index.contains(owner: ownerFQName, name: interner.intern("foreign"), arity: 0))
        #expect(!index.contains(owner: ownerFQName, name: interner.intern("local"), arity: 0))
        #expect(!index.contains(owner: ["kotlin", "collections", "Iterable"].map { interner.intern($0) },
                                name: interner.intern("touch"), arity: 1))
    }
}

/// KUU-1205: the precompiled stdlib `.kklib` synthesises `.package` records
/// for every FQ-name prefix of an imported declaration, including paths that
/// name a class (`kotlin.coroutines.CoroutineContext`). A non-wildcard import
/// of such a path must stay a declaration import: before the fix it behaved
/// like a package import and leaked the interface's nested members
/// (`Element`, `Key`, ...) into unqualified lookup, so a user-declared
/// `Element` lost to `CoroutineContext.Element` in supertype binding and the
/// `get(Key)` return-type inference.
@Suite
struct ImportedStdlibImportScopeTests {
    private let shadowingSource = """
    import kotlin.coroutines.CoroutineContext
    object Key : CoroutineContext.Key<Element>
    open class Element : CoroutineContext.Element {
        override val key: CoroutineContext.Key<*> = Key
    }
    class Derived : Element()
    fun lookup(context: CoroutineContext): Element? = context.get(Key)
    fun main() { println("ok") }
    """

    @Test
    func userElementShadowsImportedNestedMemberUnderPrecompiledStdlib() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: shadowingSource, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.options.stdlibLibraryPath != nil)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")

        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let derived = try #require(
            sema.symbols.lookupAll(fqName: [interner.intern("Derived")]).first {
                sema.symbols.symbol($0)?.kind == .class
            }
        )
        let userElement = try #require(
            sema.symbols.lookupAll(fqName: [interner.intern("Element")]).first {
                sema.symbols.symbol($0)?.kind == .class
            }
        )
        #expect(sema.symbols.directSupertypes(for: derived).contains(userElement))

        let coroutineContextElement = [
            "kotlin", "coroutines", "CoroutineContext", "Element"
        ].map(interner.intern)
        if let importedElement = sema.symbols.lookupAll(fqName: coroutineContextElement).first(where: {
            sema.symbols.symbol($0)?.kind == .interface
        }) {
            #expect(!sema.symbols.directSupertypes(for: derived).contains(importedElement))
        }
    }

    /// A non-wildcard `import <package>` still contributes that package's
    /// top-level declarations; the fix only tightens paths that resolve to a
    /// declaration, not the package-only quirk other code relies on.
    @Test
    func packageOnlyImportStillContributesMembers() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        import kotlin.coroutines
        fun context(): CoroutineContext = EmptyCoroutineContext
        fun main() { println(context()) }
        """, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    /// `import kotlin.coroutines.*` genuinely is a wildcard import and keeps
    /// exposing package members for bare-name resolution.
    @Test
    func wildcardImportStillContributesMembers() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        import kotlin.coroutines.*
        fun context(): CoroutineContext = EmptyCoroutineContext
        fun main() { println(context()) }
        """, emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    /// A wildcard import exposes declarations in its package only. In
    /// particular, kotlin.properties.* must not make kotlin.reflect.KProperty
    /// visible by its short name.
    @Test
    func wildcardImportDoesNotExposeTypesFromOtherPackages() throws {
        let ctx = try semaContext(from: [
            "package kotlin.reflect\ninterface KProperty<out V>",
            "package kotlin.properties\nclass PropertyMarker",
            """
            package consumer
            import kotlin.properties.*
            class Del { operator fun getValue(t: Any?, p: KProperty<*>) = 1 }
            """,
            """
            package explicitConsumer
            import kotlin.reflect.KProperty
            class Del { operator fun getValue(t: Any?, p: KProperty<*>) = 1 }
            """
        ], expecting: [.anySeverity("KSWIFTK-SEMA-0025", atLeast: true)], includeStdlib: true)
        let unresolvedPropertyType = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0025" && $0.message == "Unresolved type 'KProperty'."
        }
        #expect(
            unresolvedPropertyType.count == 1,
            "Expected only the declaration without its kotlin.reflect import to leave KProperty unresolved"
        )
    }
}

@Suite
struct ImplicitImportParityTests {
    @Test
    func reflectionAndSystemImportsAreRequired() throws {
        let ctx = makeContextFromSources([
            "fun missingReflect(): KClass<*> = Int::class",
            "import kotlin.reflect.KClass\nfun explicitReflect(): KClass<*> = Int::class",
            "fun missingSystem(): Nothing = exitProcess(0)",
            "import kotlin.system.exitProcess\nfun explicitSystem(): Nothing = exitProcess(0)",
        ], includeStdlib: true)
        do { try runSema(ctx) } catch {}

        let errors = ctx.errorDiagnostics
        func fileErrors(in inputIndex: Int) -> [Diagnostic] {
            errors.filter {
                guard let range = $0.primaryRange else { return false }
                return ctx.sourceManager.path(of: range.start.file).hasSuffix("/input\(inputIndex).kt")
            }
        }
        let missingReflectErrors = fileErrors(in: 0)
        let explicitReflectErrors = fileErrors(in: 1)
        let missingSystemErrors = fileErrors(in: 2)
        let explicitSystemErrors = fileErrors(in: 3)
        #expect(missingReflectErrors.contains {
            $0.message.contains("KClass") && $0.message.contains("Unresolved")
        }, "\(errors)")
        #expect(explicitReflectErrors.isEmpty, "An explicit KClass import should resolve: \(explicitReflectErrors)")
        #expect(missingSystemErrors.contains {
            $0.message.contains("exitProcess") && $0.message.contains("Unresolved")
        }, "\(errors)")
        #expect(explicitSystemErrors.isEmpty, "An explicit exitProcess import should resolve: \(explicitSystemErrors)")
    }
}
