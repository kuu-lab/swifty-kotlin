import Foundation
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MapEntriesSourceOwnershipTests {
    @Test
    func syntheticMapBindersPreserveDeclaredOwnersAndExistingIdentity() throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        let previousTypes = BundledSyntheticStubRegistration.types
        let previousSkippedCount = BundledSyntheticStubRegistration.skippedCount
        defer {
            BundledSyntheticStubRegistration.bundledIndex = previousIndex
            BundledSyntheticStubRegistration.types = previousTypes
            BundledSyntheticStubRegistration.skippedCount = previousSkippedCount
        }
        BundledSyntheticStubRegistration.bundledIndex = .empty
        BundledSyntheticStubRegistration.types = types
        BundledSyntheticStubRegistration.skippedCount = 0
        let packageFQName = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        for name in ["Map", "MutableMap", "Set", "Collection", "MutableSet", "MutableCollection"] {
            _ = phase.ensureInterfaceSymbol(named: name, in: packageFQName, symbols: symbols, interner: interner)
        }
        let mapPath = packageFQName + [interner.intern("Map")]
        let mutableMapPath = packageFQName + [interner.intern("MutableMap")]
        let entryPath = mapPath + [interner.intern("Entry")]
        let mutableEntryPath = mutableMapPath + [interner.intern("MutableEntry")]
        let keyName = interner.intern("K")
        let existingKey = symbols.define(
            kind: .typeParameter, name: keyName, fqName: mapPath + [keyName],
            declSite: nil, visibility: .private, flags: [.synthetic]
        )
        var previousBinders: [SymbolID] = []
        for _ in 0 ..< 2 {
            phase.registerSyntheticMapEntryResiduals(
                symbols: symbols, types: types, interner: interner,
                kotlinCollectionsPkg: packageFQName, bundledIndex: .empty
            )
            phase.registerSyntheticMapRuntimeResiduals(
                symbols: symbols, types: types, interner: interner,
                kotlinCollectionsPkg: packageFQName, bundledIndex: .empty
            )
            var allBinders: [SymbolID] = []
            for path in [mapPath, mutableEntryPath, mutableMapPath] {
                let owner = try #require(symbols.lookup(fqName: path))
                var binders: [SymbolID] = []
                for name in ["K", "V"].map(interner.intern) {
                    let candidates = symbols.lookupAll(fqName: path + [name])
                    try #require(candidates.count == 1)
                    let binder = try #require(candidates.first)
                    let info = try #require(symbols.symbol(binder))
                    #expect(info.kind == .typeParameter)
                    #expect(info.visibility == .private)
                    #expect(info.flags == (binder == existingKey ? [.synthetic] : []))
                    #expect(info.fqName == path + [name])
                    binders.append(binder)
                }
                #expect(types.nominalTypeParameterSymbols(for: owner) == binders)
                allBinders.append(contentsOf: binders)
            }
            #expect(allBinders.first == existingKey)
            #expect(Set(allBinders).count == 6)
            let entry = try #require(symbols.lookup(fqName: entryPath))
            #expect(types.nominalTypeParameterSymbols(for: entry) == Array(allBinders.prefix(2)))
            if !previousBinders.isEmpty {
                #expect(allBinders == previousBinders)
            }
            previousBinders = allBinders
        }
    }

    @Test(arguments: [false, true], ["entries", "keys", "values"])
    func nominalMapPropertyUsesDeclaredCheckedRuntimeRoute(withSourceLink: Bool, propertyName: String) throws {
        let (readOnlyType, mutableType) = switch propertyName {
        case "entries": ("Set<Map.Entry<String, Int>>", "MutableSet<MutableMap.MutableEntry<String, Int>>")
        case "keys": ("Set<String>", "MutableSet<String>")
        default: ("Collection<Int>", "MutableCollection<Int>")
        }
        let legacyLink = "__kk_map_\(propertyName)"
        let sourceLink = legacyLink + "_checked"
        let entryReaders = propertyName == "entries" ? """
        fun readEntryKey(entry: Map.Entry<String, Int>): String = entry.key
        fun readEntryValue(entry: Map.Entry<String, Int>): Int = entry.value
        fun mutateEntry(entry: MutableMap.MutableEntry<String, Int>): Int = entry.setValue(7)
        """ : ""
        let source = """
        fun readMapProperty(map: Map<String, Int>): \(readOnlyType) = map.\(propertyName)
        \(entryReaders)
        fun readSafeMapProperty(map: Map<String, Int>?): \(readOnlyType)? = map?.\(propertyName)
        fun Map<String, Int>.readImplicitMapProperty(): \(readOnlyType) = \(propertyName)
        fun readMutableMapProperty(map: MutableMap<String, Int>): \(mutableType) = map.\(propertyName)
        fun readSafeMutableMapProperty(map: MutableMap<String, Int>?): \(mutableType)? = map?.\(propertyName)
        fun MutableMap<String, Int>.readImplicitMutableMapProperty(): \(mutableType) = \(propertyName)
        class UserProperty(val \(propertyName): Int)
        fun readUserProperty(user: UserProperty): Int = user.\(propertyName)
        fun readMapPropertyReference(map: Map<String, Int>): \(readOnlyType) {
            val getter: () -> \(readOnlyType) = map::\(propertyName)
            return getter()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path])
            let sourcePath = "__bundled_kotlin/collections/Map/Map.kt"
            let mutableSourcePath = "__bundled_kotlin/collections/MutableMap.kt"
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let names = [
                "__bundled_kotlin/internal/Annotations.kt",
                "__bundled_kotlin/UnsafeVariance.kt",
                "__bundled_kotlin/collections/Collection.kt",
                "__bundled_kotlin/collections/Set.kt",
                "__bundled_kotlin/collections/MutableSet.kt",
                "__bundled_kotlin/collections/MutableCollection.kt",
                "__bundled_kotlin/collections/MutableIterable.kt",
                "__bundled_kotlin/collections/MutableIterator.kt",
                sourcePath,
                mutableSourcePath,
            ]
            for name in names {
                let source = try #require(sources.first { $0.path == name })
                let contents: Data
                if (name == sourcePath || name == mutableSourcePath), !withSourceLink {
                    let original = String(decoding: source.contents, as: UTF8.self)
                    let old = original.replacingOccurrences(of: "@KsSymbolName(\"\(sourceLink)\")", with: "")
                    #expect(original != old)
                    contents = Data(old.utf8)
                } else {
                    contents = source.contents
                }
                _ = ctx.sourceManager.addFile(path: source.path, contents: contents, origin: .bundledStdlib)
            }

            // Retain genuine JS nominal declarations and view factories from the
            // catalog. Unrelated conversion extensions require the wider collection
            // library and are not part of this scoped getter test.
            for name in [
                "__bundled_kotlin/js/Annotations.kt",
                "__bundled_kotlin/js/ExperimentalJsCollectionsApi.kt",
                "__bundled_kotlin/js/collections/Collections.kt",
            ] {
                let source = try #require(sources.first { $0.path == name })
                var contents = source.contents
                if name.hasSuffix("/Collections.kt") {
                    var text = String(decoding: contents, as: UTF8.self)
                    let start = try #require(text.range(of: "@ExperimentalJsCollectionsApi\n@SinceKotlin"))
                    let end = try #require(text.range(of: "@PublishedApi\ninternal fun <K, V> createJsMapViewFrom"))
                    try #require(start.lowerBound < end.lowerBound)
                    text.removeSubrange(start.lowerBound..<end.lowerBound)
                    contents = Data(text.utf8)
                }
                _ = ctx.sourceManager.addFile(path: source.path, contents: contents, origin: .bundledStdlib)
            }
            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError, "(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let owner = ["kotlin", "collections", "Map"].map(ctx.interner.intern)
            let name = ctx.interner.intern(propertyName)
            let ast = try #require(ctx.ast)
            let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
            #expect(index.containsSourceLinkedMemberProperty(owner: owner, name: name, link: sourceLink) == withSourceLink)
            #expect(!index.containsSourceLinkedMemberProperty(owner: owner, name: name, link: legacyLink))
            let otherLink = propertyName == "entries" ? "__kk_map_keys" : "__kk_map_entries"
            #expect(!index.containsSourceLinkedMemberProperty(owner: owner, name: name, link: otherLink))
            let properties = sema.symbols.lookupAll(fqName: owner + [name]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            let symbol = try #require(sema.symbols.symbol(property))
            #expect(symbol.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == sourcePath)
            let link = withSourceLink ? sourceLink : legacyLink
            #expect(sema.symbols.externalLinkName(for: property) == link)
            let mutableOwner = ["kotlin", "collections", "MutableMap"].map(ctx.interner.intern)
            #expect(index.containsSourceLinkedMemberProperty(owner: mutableOwner, name: name, link: sourceLink) == withSourceLink)
            if propertyName == "entries" {
                let entryPaths = [
                    owner + [ctx.interner.intern("Entry")],
                    mutableOwner + [ctx.interner.intern("MutableEntry")],
                ]
                #expect(entryPaths.allSatisfy { index.containsNominal(fqName: $0) })
                #expect(index.contains(owner: entryPaths[0], name: ctx.interner.intern("key"), arity: 0))
                #expect(index.contains(owner: entryPaths[0], name: ctx.interner.intern("value"), arity: 0))
                #expect(index.contains(owner: entryPaths[1], name: ctx.interner.intern("setValue"), arity: 1))
                let earlySymbols = SymbolTable()
                let earlyTypes = TypeSystem()
                earlyTypes.symbolTable = earlySymbols
                let phase = DataFlowSemaPhase()
                let collectionPackage = phase.ensurePackage(
                    path: ["kotlin", "collections"], symbols: earlySymbols, interner: ctx.interner
                )
                for nominal in ["Map", "MutableMap"] {
                    _ = phase.ensureInterfaceSymbol(named: nominal, in: collectionPackage, symbols: earlySymbols, interner: ctx.interner)
                }
                phase.registerSyntheticMapEntryResiduals(
                    symbols: earlySymbols, types: earlyTypes, interner: ctx.interner,
                    kotlinCollectionsPkg: collectionPackage, bundledIndex: index
                )
                for entryPath in entryPaths {
                    #expect((earlySymbols.lookupNominal(fqName: entryPath) == nil) == withSourceLink)
                }
                if withSourceLink {
                    for (entryPath, expectedOwner, sourceFile, variances) in [
                        (entryPaths[0], owner, sourcePath, [TypeVariance.out, TypeVariance.out]),
                        (entryPaths[1], mutableOwner, mutableSourcePath, [TypeVariance.invariant, TypeVariance.invariant]),
                    ] {
                        let entry = try #require(sema.symbols.lookupNominal(fqName: entryPath))
                        let entryInfo = try #require(sema.symbols.symbol(entry))
                        let parent = try #require(sema.symbols.lookupNominal(fqName: expectedOwner))
                        #expect(sema.symbols.parentSymbol(for: entry) == parent)
                        #expect(entryInfo.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == sourceFile)
                        #expect(!sema.symbols.isSyntheticStubSymbol(entry))
                        let parameters = sema.types.nominalTypeParameterSymbols(for: entry)
                        #expect(parameters.count == 2)
                        #expect(parameters.allSatisfy {
                            sema.symbols.symbol($0)?.fqName.starts(with: entryPath) == true
                        })
                        #expect(parameters.map { sema.symbols.symbol($0)?.name } == [ctx.interner.intern("K"), ctx.interner.intern("V")])
                        #expect(Set(parameters).isDisjoint(with: sema.types.nominalTypeParameterSymbols(for: parent)))
                        #expect(sema.types.nominalTypeParameterVariances(for: entry) == variances)
                    }
                }
            }
            let mutableProperties = sema.symbols.lookupAll(fqName: mutableOwner + [name]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(mutableProperties.count == 1)
            let mutableProperty = try #require(mutableProperties.first)
            #expect(sema.symbols.externalLinkName(for: mutableProperty) == link)

            let kir = try #require(ctx.kir)
            let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
                guard case let .function(function) = decl else { return nil }
                return function
            }
            // Keep legacy direct/safe reads compatible. A fresh source-linked
            // declaration also selects the checked getter on a bare read.
            let readers = ["readMapProperty", "readSafeMapProperty", "readMutableMapProperty", "readSafeMutableMapProperty"]
                + (withSourceLink ? ["readImplicitMapProperty", "readImplicitMutableMapProperty"] : [])
            for readerName in readers {
                let reader = try #require(functions.first { ctx.interner.resolve($0.name) == readerName })
                #expect(reader.body.contains { inst in
                    guard case let .call(_, callee, args, _, canThrow, _, _, _) = inst else { return false }
                    return ctx.interner.resolve(callee) == link && args.count == 1 && canThrow == withSourceLink
                }, "selected declared getter in \(readerName)")
            }
            if withSourceLink {
                let wrapper = try #require(functions.first {
                    ctx.interner.resolve($0.name).hasPrefix("kk_lambda_property_getter_")
                })
                #expect(wrapper.body.contains { inst in
                    guard case let .call(symbol, _, _, _, canThrow, _, _, _) = inst,
                          let symbol else { return false }
                    return canThrow && sema.symbols.functionSignature(for: symbol)?.canThrow == true
                })
            }
            let userReader = try #require(functions.first { ctx.interner.resolve($0.name) == "readUserProperty" })
            #expect(!userReader.body.contains { inst in
                guard case let .call(_, callee, _, _, _, _, _, _) = inst else { return false }
                return ctx.interner.resolve(callee) == link
            })
        }
    }
}

@Suite
struct MapSizeSourceOwnershipTests {
    @Test(arguments: [false, true])
    func nominalSizeUsesDeclaredCheckedRuntimeRoute(withSourceLink: Bool) throws {
        let source = """
        fun readMapSize(map: Map<String, Int>): Int = map.size
        fun readSafeMapSize(map: Map<String, Int>?): Int? = map?.size
        fun Map<String, Int>.readImplicitMapSize(): Int = size
        class UserSize(val size: Int)
        fun readUserSize(user: UserSize): Int = user.size
        fun readMapSizeReference(map: Map<String, Int>): Int {
            val getter: () -> Int = map::size
            return getter()
        }
        """
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path])
            let sourcePath = "__bundled_kotlin/collections/Map/Map.kt"
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let names = [
                "__bundled_kotlin/internal/Annotations.kt",
                "__bundled_kotlin/UnsafeVariance.kt",
                "__bundled_kotlin/collections/Collection.kt",
                "__bundled_kotlin/collections/Set.kt",
                sourcePath,
            ]
            for name in names {
                let source = try #require(sources.first { $0.path == name })
                let contents: Data
                if name == sourcePath, !withSourceLink {
                    let original = String(decoding: source.contents, as: UTF8.self)
                    let old = original.replacingOccurrences(of: "@KsSymbolName(\"__kk_map_size_checked\")", with: "")
                    #expect(original != old)
                    contents = Data(old.utf8)
                } else {
                    contents = source.contents
                }
                _ = ctx.sourceManager.addFile(path: source.path, contents: contents, origin: .bundledStdlib)
            }

            try runToLowering(ctx)
            #expect(!ctx.diagnostics.hasError, "(ctx.diagnostics.diagnostics)")
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0102" })
            let sema = try #require(ctx.sema)
            let owner = ["kotlin", "collections", "Map"].map(ctx.interner.intern)
            let name = ctx.interner.intern("size")
            let ast = try #require(ctx.ast)
            let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: ctx.interner)
            #expect(index.containsSourceLinkedMemberProperty(owner: owner, name: name, link: "__kk_map_size_checked") == withSourceLink)
            #expect(!index.containsSourceLinkedMemberProperty(owner: owner, name: name, link: "__kk_map_keys"))
            let properties = sema.symbols.lookupAll(fqName: owner + [name]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            #expect(properties.count == 1)
            let property = try #require(properties.first)
            let symbol = try #require(sema.symbols.symbol(property))
            #expect(symbol.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == sourcePath)
            #expect(sema.symbols.propertyType(for: property) == sema.types.intType)
            let link = withSourceLink ? "__kk_map_size_checked" : "__kk_map_size"
            #expect(sema.symbols.externalLinkName(for: property) == link)

            let kir = try #require(ctx.kir)
            let functions = kir.arena.declarations.compactMap { decl -> KIRFunction? in
                guard case let .function(function) = decl else { return nil }
                return function
            }
            // Keep legacy direct/safe reads compatible. A fresh source-linked
            // declaration also selects the checked getter on a bare read.
            let readers = ["readMapSize", "readSafeMapSize"] + (withSourceLink ? ["readImplicitMapSize"] : [])
            for readerName in readers {
                let reader = try #require(functions.first { ctx.interner.resolve($0.name) == readerName })
                #expect(reader.body.contains { inst in
                    guard case let .call(_, callee, args, _, canThrow, _, _, _) = inst else { return false }
                    return ctx.interner.resolve(callee) == link && args.count == 1 && canThrow == withSourceLink
                }, "selected declared getter in \(readerName)")
            }
            if withSourceLink {
                let wrapper = try #require(functions.first {
                    ctx.interner.resolve($0.name).hasPrefix("kk_lambda_property_getter_")
                })
                #expect(wrapper.body.contains { inst in
                    guard case let .call(symbol, _, _, _, canThrow, _, _, _) = inst,
                          let symbol else { return false }
                    return canThrow && sema.symbols.functionSignature(for: symbol)?.canThrow == true
                })
            }
            let userReader = try #require(functions.first { ctx.interner.resolve($0.name) == "readUserSize" })
            #expect(!userReader.body.contains { inst in
                guard case let .call(_, callee, _, _, _, _, _, _) = inst else { return false }
                return ctx.interner.resolve(callee) == link
            })
        }
    }
}

extension MapEntriesSourceOwnershipTests {
    @Test(arguments: ["empty", "symbol", "nominal", "both", "legacy"])
    func importedMutableMapRetainsDecodedSupertypeAuthority(metadata: String) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols

        let packagePath = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        let mapPath = packagePath + [interner.intern("Map")]
        let mutablePath = packagePath + [interner.intern("MutableMap")]
        func owner(_ path: [InternedString], imported: Bool, variances: [TypeVariance]) throws -> (SymbolID, [SymbolID]) {
            let id = symbols.define(
                kind: .interface, name: try #require(path.last), fqName: path,
                declSite: nil, visibility: .public, flags: imported ? [.importedLibrary] : [.synthetic]
            )
            let binders = ["Key", "Value"].map { name -> SymbolID in
                let nameID = interner.intern(name)
                let binder = symbols.define(
                    kind: .typeParameter, name: nameID, fqName: path + [nameID],
                    declSite: nil, visibility: .private, flags: imported ? [.importedLibrary] : [.synthetic]
                )
                symbols.setParentSymbol(id, for: binder)
                return binder
            }
            types.setNominalTypeParameterSymbols(binders, for: id)
            types.setNominalTypeParameterVariances(variances, for: id)
            return (id, binders)
        }
        let legacy = metadata == "legacy"
        let (map, mapBinders) = try owner(mapPath, imported: true, variances: [.invariant, .out])
        let (mutable, mutableBinders) = try owner(mutablePath, imported: !legacy, variances: [.invariant, .invariant])
        let (marker, _) = try owner(packagePath + [interner.intern("Marker")], imported: true, variances: [.invariant, .out])
        let markerArguments: [TypeArg] = [.invariant(types.stringType), .out(types.intType)]
        symbols.setDirectSupertypes([marker], for: mutable)
        types.setNominalDirectSupertypes([marker], for: mutable)
        symbols.setSupertypeTypeArgs(markerArguments, for: mutable, supertype: marker)
        types.setNominalSupertypeTypeArgs(markerArguments, for: mutable, supertype: marker)
        let declaredArguments: [TypeArg] = mutableBinders.map {
            .invariant(types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
        }
        if metadata == "symbol" || metadata == "both" {
            symbols.setDirectSupertypes([marker, map], for: mutable)
            symbols.setSupertypeTypeArgs(declaredArguments, for: mutable, supertype: map)
        }
        if metadata == "nominal" || metadata == "both" {
            types.setNominalDirectSupertypes([marker, map], for: mutable)
            types.setNominalSupertypeTypeArgs(declaredArguments, for: mutable, supertype: map)
        }
        var previousBinders: [SymbolID]?
        for _ in 0 ..< 2 {
            phase.registerSyntheticMapRuntimeResiduals(
                symbols: symbols, types: types, interner: interner,
                kotlinCollectionsPkg: packagePath, bundledIndex: .empty,
                importedMapParameters: (mapBinders[0], mapBinders[1])
            )
            #expect(types.nominalTypeParameterSymbols(for: map) == mapBinders)
            let binders = types.nominalTypeParameterSymbols(for: mutable)
            try #require(binders.count == 2)
            if !legacy {
                #expect(binders == mutableBinders)
                #expect(Set(symbols.directSupertypes(for: mutable)) == Set([marker, map]))
                #expect(Set(types.directNominalSupertypes(for: mutable)) == Set([marker, map]))
                #expect(symbols.supertypeTypeArgs(for: mutable, supertype: marker) == markerArguments)
                #expect(types.nominalSupertypeTypeArgs(for: mutable, supertype: marker) == markerArguments)
            } else {
                #expect(symbols.directSupertypes(for: mutable) == [map])
                #expect(types.directNominalSupertypes(for: mutable) == [map])
            }
            let fallbackArguments: [TypeArg] = [
                .invariant(types.make(.typeParam(TypeParamType(symbol: binders[0], nullability: .nonNull)))),
                .out(types.make(.typeParam(TypeParamType(symbol: binders[1], nullability: .nonNull)))),
            ]
            let expected = legacy || metadata == "empty" ? fallbackArguments : declaredArguments
            #expect(symbols.supertypeTypeArgs(for: mutable, supertype: map) == expected)
            #expect(types.nominalSupertypeTypeArgs(for: mutable, supertype: map) == expected)
            if let previousBinders { #expect(previousBinders == binders) }
            previousBinders = binders
        }
    }

    @Test(arguments: [0, 1, 2])
    func syntheticMapPropertiesKeepDistinctOwnersAndCollectionShapes(importMode: Int) throws {
        let importedChecked = importMode == 2
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let packagePath = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        for name in ["Map", "MutableMap", "Set", "Collection", "MutableSet", "MutableCollection"] {
            _ = phase.ensureInterfaceSymbol(named: name, in: packagePath, symbols: symbols, interner: interner)
        }
        let mapPath = packagePath + [interner.intern("Map")]
        let mutablePath = packagePath + [interner.intern("MutableMap")]
        _ = phase.ensureInterfaceSymbol(named: "Entry", in: mapPath, symbols: symbols, interner: interner)
        _ = phase.ensureInterfaceSymbol(named: "MutableEntry", in: mutablePath, symbols: symbols, interner: interner)
        let map = try #require(symbols.lookup(fqName: mapPath))
        let keysName = interner.intern("keys")
        let existingKeys = symbols.define(
            kind: .property, name: keysName, fqName: mapPath + [keysName],
            declSite: nil, visibility: .public, flags: importMode == 0 ? [] : [.importedLibrary]
        )
        symbols.setParentSymbol(map, for: existingKeys)
        let declaredKeysType: TypeID
        if importedChecked {
            let set = try #require(symbols.lookupNominal(fqName: packagePath + [interner.intern("Set")]))
            let key = phase.ensureSyntheticTypeParameterSymbol(
                named: "K", in: mapPath, symbols: symbols, interner: interner
            )
            let keyType = types.make(.typeParam(TypeParamType(symbol: key, nullability: .nonNull)))
            declaredKeysType = types.make(.classType(ClassType(
                classSymbol: set, args: [.invariant(keyType)], nullability: .nonNull
            )))
            symbols.setExternalLinkName("__kk_map_keys_checked", for: existingKeys)
        } else {
            // Bare or unchecked import still uses the existing fallback.
            declaredKeysType = types.intType
            if importMode == 1 {
                symbols.setExternalLinkName("__kk_map_keys", for: existingKeys)
            }
        }
        symbols.setPropertyType(declaredKeysType, for: existingKeys)

        let rows = [
            (mapPath, [("entries", "Set"), ("keys", "Set"), ("values", "Collection"), ("size", "Int")]),
            (mutablePath, [("entries", "MutableSet"), ("keys", "MutableSet"), ("values", "MutableCollection")]),
        ]
        var previousIDs: [SymbolID] = []
        for _ in 0 ..< 2 {
            phase.registerSyntheticMapRuntimeResiduals(
                symbols: symbols, types: types, interner: interner,
                kotlinCollectionsPkg: packagePath, bundledIndex: .empty
            )
            var ids: [SymbolID] = []
            for (ownerPath, propertyRows) in rows {
                let owner = try #require(symbols.lookupNominal(fqName: ownerPath))
                for (propertyName, typeName) in propertyRows {
                    let path = ownerPath + [interner.intern(propertyName)]
                    let candidates = symbols.lookupAll(fqName: path)
                    try #require(candidates.count == 1)
                    let id = try #require(candidates.first)
                    #expect(symbols.symbol(id)?.kind == .property)
                    #expect(symbols.parentSymbol(for: id) == owner)
                    if owner == map, propertyName == "keys" {
                        #expect(id == existingKeys)
                        if importedChecked {
                            #expect(symbols.propertyType(for: id) == declaredKeysType)
                            #expect(symbols.externalLinkName(for: id) == "__kk_map_keys_checked")
                        } else {
                            #expect(symbols.externalLinkName(for: id) == "__kk_map_keys")
                        }
                    } else {
                        #expect(symbols.externalLinkName(for: id) == "__kk_map_\(propertyName)")
                    }
                    let type = try #require(symbols.propertyType(for: id))
                    if typeName == "Int" {
                        #expect(type == types.intType)
                    } else {
                        let typePath = packagePath + [interner.intern(typeName)]
                        let typeSymbol = try #require(symbols.lookupNominal(fqName: typePath))
                        guard case let .classType(classType) = types.kind(of: type) else {
                            Issue.record("Expected collection property type")
                            continue
                        }
                        #expect(classType.classSymbol == typeSymbol)
                        #expect(classType.args.count == 1)
                    }
                    #expect(symbols.externalLinkName(for: id)?.isEmpty == false)
                    ids.append(id)
                }
            }
            #expect(ids.count == 7)
            #expect(Set(ids).count == 7)
            if !previousIDs.isEmpty {
                #expect(ids == previousIDs)
            }
            previousIDs = ids
        }
    }
}
