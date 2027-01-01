#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendMapHOFTests {
    /// The legacy `kk_map_*` HOF ABI surface, in LLVM IR call / declaration
    /// form. The trailing `(` keeps `@kk_map_map` from matching a longer name
    /// with the same prefix.
    private static let legacyMapHOFIRCallees = [
        "@kk_map_map(", "@kk_map_filter(", "@kk_map_forEach(",
        "@kk_map_mapValues(", "@kk_map_mapKeys(",
        "@kk_map_filterKeys(", "@kk_map_filterValues(",
        "@kk_map_flatMap(", "@kk_map_any(", "@kk_map_all(", "@kk_map_none(",
        "@kk_map_maxByOrNull(", "@kk_map_minByOrNull(",
    ]

    private static let allFamiliesSource = """
    fun main() {
        val m: Map<String, Int> = mapOf("a" to 1, "b" to 2, "c" to 3)
        println(m.map { it.value })
        println(m.filter { it.value > 1 })
        println(m.filterNot { it.value > 1 })
        println(m.mapNotNull { if (it.value > 1) it.value else null })
        m.forEach { println(it.key) }
        println(m.mapValues { it.value * 2 })
        println(m.mapKeys { it.key + "!" })
        println(m.filterKeys { it != "a" })
        println(m.filterValues { it != 1 })
        println(m.flatMap { listOf(it.value, it.value) })
        println(m.any { it.value > 2 })
        println(m.all { it.value > 0 })
        println(m.none { it.value < 0 })
        println(m.maxByOrNull { it.value })
        println(m.minByOrNull { it.value })
    }
    """

    private func expectNoLegacyMapHOFIR(_ ir: String) {
        for legacy in Self.legacyMapHOFIRCallees {
            #expect(!ir.contains(legacy), "the legacy rewrite \(legacy) must not reach codegen")
        }
    }

    private func readGeneratedIR(_ ctx: CompilationContext) throws -> String {
        #expect(!ctx.diagnostics.hasError, "diagnostics: \(ctx.diagnostics.diagnostics)")
        let llvmPath = try #require(ctx.generatedLLVMIRPath)
        return try String(contentsOfFile: llvmPath, encoding: .utf8)
    }

    @Test
    func mapHOFKeepSourceCalleesThroughStdlibArtifact() throws {
        try withTemporaryFile(contents: Self.allFamiliesSource) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try makeArtifactCompilationContext(
                inputs: [path],
                moduleName: "MapHOFArtifactIR",
                emit: .llvmIR,
                outputPath: outputBase
            )
            try runToKIR(ctx)
            try LoweringPhase().run(ctx)
            try CodegenPhase().run(ctx)

            expectNoLegacyMapHOFIR(try readGeneratedIR(ctx))
        }
    }

    @Test
    func mapHOFKeepSourceCalleesWithStdlibFromSource() throws {
        try withTemporaryFile(contents: Self.allFamiliesSource) { path in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .path
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "MapHOFSourceIR",
                emit: .llvmIR,
                outputPath: outputBase,
                allowDefaultStdlibLibrary: false
            )

            expectNoLegacyMapHOFIR(try readGeneratedIR(ctx))
        }
    }

}


@Suite
struct CanonicalMapEntryFallbackOwnershipTests {
    @Test(arguments: [true, false])
    func importedMapOwnersKeepDeclaredBindersOrLegacyFallback(hasGenerics: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("MapOwners.kklib")
        let providerPath = "/virtual/map-binders.kt", clientPath = "/virtual/map-client.kt"
        let provider = hasGenerics ? """
            package kotlin.collections
            interface Map<Key, out Value> {
                fun ownKey(): Key
                fun ownLookup(key: Key): Value
            }
            interface MutableMap<Key, Value> : Map<Key, Value> {
                fun ownPut(key: Key, value: Value): Value
            }
            """ : """
            package kotlin.collections
            interface Map { fun ownKey(): Int }
            interface MutableMap : Map { fun ownPut(): Int }
            """
        let positive = hasGenerics ? """
            package client
            fun readKey(m: Map<Int, String>): Int = m.ownKey()
            fun readValue(m: Map<Int, String>): String = m.ownLookup(1)
            fun writeValue(m: MutableMap<Int, String>): String = m.ownPut(1, "value")
            fun inherited(m: MutableMap<Int, String>): Int = m.ownKey()
            """ : """
            package client
            fun readKey(m: Map): Int = m.ownKey()
            fun writeValue(m: MutableMap): Int = m.ownPut()
            """
        let negative = hasGenerics
            ? #"package client; fun bad(m: Map<Int,String>): String = m.ownLookup("wrong")"#
            : "package client; fun bad(m: Map): String = m.ownKey()"
        let producer = CompilerTestSupport.makeCompilationContext(
            inputs: [providerPath], moduleName: "MapOwners", emit: .library,
            outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        try CompilerTestSupport.runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        try #require(!producer.diagnostics.hasError)

        func context(_ source: String, imported: Bool) -> CompilationContext {
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [clientPath] : [providerPath, clientPath],
                searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported {
                _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
            }
            _ = ctx.sourceManager.addFile(path: clientPath, contents: Data(source.utf8))
            return ctx
        }
        for imported in [false, true] {
            let ctx = context(positive, imported: imported)
            try CompilerTestSupport.runSema(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let pkg = ["kotlin", "collections"].map(ctx.interner.intern)
            let mapPath = pkg + [ctx.interner.intern("Map")]
            let mutablePath = pkg + [ctx.interner.intern("MutableMap")]
            let map = try #require(sema.symbols.lookupNominal(fqName: mapPath))
            let mutable = try #require(sema.symbols.lookupNominal(fqName: mutablePath))
            let mapParams = sema.types.nominalTypeParameterSymbols(for: map)
            let mutableParams = sema.types.nominalTypeParameterSymbols(for: mutable)
            if hasGenerics || imported {
                #expect(mapParams.count == 2)
                #expect(mutableParams.count == 2)
                #expect(Set(mapParams).isDisjoint(with: mutableParams))
                #expect(sema.types.nominalTypeParameterVariances(for: map) == [.invariant, .out])
                #expect(sema.types.nominalTypeParameterVariances(for: mutable) == [.invariant, .invariant])
            } else {
                #expect(mapParams.isEmpty && mutableParams.isEmpty)
            }
            for (owner, path, params, members) in [
                (map, mapPath, mapParams, hasGenerics ? ["ownKey", "ownLookup"] : ["ownKey"]),
                (mutable, mutablePath, mutableParams, ["ownPut"]),
            ] {
                for member in members {
                    let id = try #require(sema.symbols.lookup(fqName: path + [ctx.interner.intern(member)]))
                    let signature = try #require(sema.symbols.functionSignature(for: id))
                    #expect(signature.typeParameterSymbols == (hasGenerics ? params : []))
                    #expect(signature.classTypeParameterCount == (hasGenerics ? 2 : 0))
                }
                if hasGenerics {
                    #expect(params.allSatisfy { sema.types.nominalOwner(ofTypeParameter: $0) == owner })
                    if !imported {
                        #expect(params.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["Key", "Value"])
                    }
                } else if imported {
                    #expect(params.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["K", "V"])
                    #expect(params.allSatisfy { sema.types.nominalOwner(ofTypeParameter: $0) == owner })
                }
            }
            if hasGenerics {
                let expected: [TypeArg] = mutableParams.map {
                    .invariant(sema.types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
                }
                #expect(sema.types.nominalSupertypeTypeArgs(for: mutable, supertype: map) == expected)
                #expect(sema.symbols.supertypeTypeArgs(for: mutable, supertype: map) == expected)
            }
            if imported {
                let entry = try #require(sema.symbols.lookupNominal(fqName: mapPath + [ctx.interner.intern("Entry")]))
                let legacyPair = ["K", "V"].compactMap { sema.symbols.lookup(fqName: mapPath + [ctx.interner.intern($0)]) }
                #expect(legacyPair.count == 2)
                #expect(sema.types.nominalTypeParameterSymbols(for: entry) == legacyPair)
                if hasGenerics { #expect(Set(legacyPair).isDisjoint(with: mapParams)) }
            }
            let invalid = context(negative, imported: imported)
            try CompilerTestSupport.runSema(invalid)
            #expect(invalid.diagnostics.diagnostics.contains { $0.severity == .error })
            if imported {
                #expect(invalid.diagnostics.diagnostics.contains {
                    $0.code == (hasGenerics ? "KSWIFTK-TYPE-0001" : "KSWIFTK-SEMA-0469")
                })
            }
        }
    }

    @Test(arguments: [true, false])
    func importedNestedMapEntriesKeepIndependentBinders(hasGenerics: Bool) throws {
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("NestedMapOwners.kklib")
        let providerPath = "/virtual/nested-map-owner.kt", clientPath = "/virtual/nested-map-client.kt"
        let provider = hasGenerics ? """
            package kotlin.collections
            interface Map<Key, out Value> {
                interface Entry<out EntryKey, out EntryValue> {
                    val key: EntryKey
                    val value: EntryValue
                }
                fun ownEntry(): Entry<Key, Value>
            }
            interface MutableMap<Key, Value> : Map<Key, Value> {
                interface MutableEntry<EntryKey, EntryValue> : Map.Entry<EntryKey, EntryValue> {
                    fun setValue(value: EntryValue): EntryValue
                }
                fun ownMutableEntry(): MutableEntry<Key, Value>
            }
            """ : """
            package kotlin.collections
            interface Map<Key, out Value> {
                interface Entry { val key: Int; val value: String }
                fun ownEntry(): Entry
            }
            interface MutableMap<Key, Value> : Map<Key, Value> {
                interface MutableEntry : Map.Entry {
                    fun setValue(value: String): String
                }
                fun ownMutableEntry(): MutableEntry
            }
            """
        let suffix = hasGenerics ? "<Int,String>" : ""
        let positive = """
            package client
            fun getKey(e: Map.Entry\(suffix)): Int = e.key
            fun getValue(e: Map.Entry\(suffix)): String = e.value
            fun change(e: MutableMap.MutableEntry\(suffix)): String = e.setValue("new")
            fun inherited(e: MutableMap.MutableEntry\(suffix)): Int = e.key
            fun nested(m: Map<Int,String>): Int = m.ownEntry().key
            """
        let negative = """
            package client
            fun bad(e: MutableMap.MutableEntry\(suffix)): String = e.setValue(1)
            """
        let producer = CompilerTestSupport.makeCompilationContext(
            inputs: [providerPath], moduleName: "NestedMapOwners", emit: .library,
            outputPath: library.path, includeStdlib: false, allowDefaultStdlibLibrary: false
        )
        _ = producer.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8))
        try CompilerTestSupport.runToLowering(producer)
        try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
        try CodegenPhase().run(producer)
        try #require(!producer.diagnostics.hasError)
        func context(_ source: String, imported: Bool) -> CompilationContext {
            let ctx = CompilerTestSupport.makeCompilationContext(
                inputs: imported ? [clientPath] : [providerPath, clientPath],
                searchPaths: imported ? [library.path] : [],
                includeStdlib: false, allowDefaultStdlibLibrary: false
            )
            if !imported { _ = ctx.sourceManager.addFile(path: providerPath, contents: Data(provider.utf8)) }
            _ = ctx.sourceManager.addFile(path: clientPath, contents: Data(source.utf8))
            return ctx
        }
        for imported in [false, true] {
            let ctx = context(positive, imported: imported)
            try CompilerTestSupport.runSema(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let pkg = ["kotlin", "collections"].map(ctx.interner.intern)
            let mapPath = pkg + [ctx.interner.intern("Map")]
            let mutableMapPath = pkg + [ctx.interner.intern("MutableMap")]
            let entryPath = mapPath + [ctx.interner.intern("Entry")]
            let mutableEntryPath = mutableMapPath + [ctx.interner.intern("MutableEntry")]
            let map = try #require(sema.symbols.lookupNominal(fqName: mapPath))
            let mutableMap = try #require(sema.symbols.lookupNominal(fqName: mutableMapPath))
            let entry = try #require(sema.symbols.lookupNominal(fqName: entryPath))
            let mutableEntry = try #require(sema.symbols.lookupNominal(fqName: mutableEntryPath))
            let entryParams = sema.types.nominalTypeParameterSymbols(for: entry)
            let mutableParams = sema.types.nominalTypeParameterSymbols(for: mutableEntry)
            #expect(sema.symbols.parentSymbol(for: entry) == map)
            #expect(sema.symbols.parentSymbol(for: mutableEntry) == mutableMap)
            let setValue = try #require(sema.symbols.lookup(fqName: mutableEntryPath + [ctx.interner.intern("setValue")]))
            let signature = try #require(sema.symbols.functionSignature(for: setValue))
            if hasGenerics {
                let allBinders = sema.types.nominalTypeParameterSymbols(for: map)
                    + sema.types.nominalTypeParameterSymbols(for: mutableMap) + entryParams + mutableParams
                #expect(allBinders.count == 8 && Set(allBinders).count == 8)
                #expect(sema.types.nominalTypeParameterVariances(for: entry) == [.out, .out])
                #expect(sema.types.nominalTypeParameterVariances(for: mutableEntry) == [.invariant, .invariant])
                #expect(entryParams.allSatisfy { sema.types.nominalOwner(ofTypeParameter: $0) == entry })
                #expect(mutableParams.allSatisfy { sema.types.nominalOwner(ofTypeParameter: $0) == mutableEntry })
                try #require(entryParams.count == 2 && mutableParams.count == 2)
                for (name, binder) in zip(["key", "value"], entryParams) {
                    let property = try #require(sema.symbols.lookup(fqName: entryPath + [ctx.interner.intern(name)]))
                    let type = try #require(sema.symbols.propertyType(for: property))
                    #expect(sema.types.kind(of: type) == .typeParam(TypeParamType(symbol: binder, nullability: .nonNull)))
                }
                #expect(signature.typeParameterSymbols == mutableParams)
                #expect(signature.classTypeParameterCount == 2)
                let expected: [TypeArg] = mutableParams.map {
                    .invariant(sema.types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
                }
                #expect(sema.types.nominalSupertypeTypeArgs(for: mutableEntry, supertype: entry) == expected)
                #expect(sema.symbols.supertypeTypeArgs(for: mutableEntry, supertype: entry) == expected)
            } else {
                #expect(signature.typeParameterSymbols.isEmpty && signature.classTypeParameterCount == 0)
                if imported {
                    let legacy = ["K", "V"].compactMap { sema.symbols.lookup(fqName: mapPath + [ctx.interner.intern($0)]) }
                    #expect(legacy.count == 2 && entryParams == legacy)
                    #expect(mutableParams.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve) == ["K", "V"])
                    let expected: [TypeArg] = mutableParams.map {
                        .out(sema.types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
                    }
                    #expect(sema.types.nominalSupertypeTypeArgs(for: mutableEntry, supertype: entry) == expected)
                    #expect(sema.symbols.supertypeTypeArgs(for: mutableEntry, supertype: entry) == expected)
                } else {
                    #expect(entryParams.isEmpty && mutableParams.isEmpty)
                }
            }
            let invalid = context(negative, imported: imported)
            try CompilerTestSupport.runSema(invalid)
            #expect(invalid.diagnostics.diagnostics.contains { $0.severity == .error })
            if imported {
                #expect(invalid.diagnostics.diagnostics.contains {
                    $0.code == (hasGenerics ? "KSWIFTK-TYPE-0001" : "KSWIFTK-SEMA-0473")
                })
            }
        }
    }

    @Test(arguments: ["factorySource", "factoryArtifact", "canonicalSource", "canonicalArtifact",
                      "foreignSource", "foreignArtifact"])
    func fallbackElementOwnersMustBeActualCanonicalEntryInterfaces(mode: String) throws {
        let imported = mode.hasSuffix("Artifact")
        let factory = mode.hasPrefix("factory")
        let canonical = mode.hasPrefix("canonical")
        let directory = try makeBackendTestTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let library = directory.appendingPathComponent("MapEntryOwners.kklib")
        let provider: [(String, String)]
        if factory {
            provider = [("/virtual/map-owner.kt", """
                package kotlin.collections
                interface Map<K,V> { fun Entry(): String }
                """)]
        } else if canonical {
            provider = [("/virtual/map-owner.kt", """
                package kotlin.collections
                interface Map<K,V> {
                    fun Entry(): String
                    interface Entry<K,V> { val key: K; val value: V }
                }
                """)]
        } else {
            provider = [("/virtual/map-owner.kt", "package kotlin.collections; interface Map<K,V>"),
                        ("/virtual/foreign-entry.kt", "package foreign; interface Entry<K,V>")]
        }
        if imported {
            let producer = CompilerTestSupport.makeCompilationContext(inputs: provider.map(\.0),
                moduleName: "MapEntryOwners", emit: .library, outputPath: library.path,
                includeStdlib: false, allowDefaultStdlibLibrary: false)
            for (path, source) in provider {
                _ = producer.sourceManager.addFile(path: path, contents: Data(source.utf8))
            }
            try CompilerTestSupport.runToLowering(producer)
            try #require(!producer.diagnostics.hasError, "\(producer.diagnostics.diagnostics)")
            try CodegenPhase().run(producer)
        }
        func context(_ source: String) -> CompilationContext {
            let path = "/virtual/map-consumer.kt"
            let all = imported ? [(path, source)] : provider + [(path, source)]
            let ctx = CompilerTestSupport.makeCompilationContext(inputs: all.map(\.0),
                searchPaths: imported ? [library.path] : [], includeStdlib: false, allowDefaultStdlibLibrary: false)
            for (path, contents) in all {
                _ = ctx.sourceManager.addFile(path: path, contents: Data(contents.utf8))
            }
            return ctx
        }
        let source = """
            package client
            fun witness(m: Map<Int,String>): Map<Int,String> = m
            """ + ((factory || canonical) ? "\nfun own(m: Map<Int,String>): String = m.Entry()" : "")
            + (canonical ? "\nfun real(e: Map.Entry<Int,String>): Int = e.key" : "")
        let ctx = context(source)
        try CompilerTestSupport.runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let names = KnownCompilerNames(interner: interner)
        let driver = TypeCheckDriver(ast: ast, sema: sema, compilationContext: ctx,
            sourceManager: ctx.sourceManager, solver: ConstraintSolver(), resolver: OverloadResolver(),
            dataFlow: DataFlowAnalyzer(), interner: interner, diagnostics: ctx.diagnostics)
        let receivers = ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .nameRef(name, _) = expression, name == interner.intern("m") else { return nil }
            let id = ExprID(rawValue: Int32(index))
            guard let type = sema.bindings.exprType(for: id),
                  case let .classType(nominal) = sema.types.kind(of: type),
                  sema.symbols.symbol(nominal.classSymbol)?.fqName == names.kotlinCollectionsMapFQName
            else { return nil }
            return id
        }
        let receiver = try #require(receivers.first)
        let receiverType = try #require(sema.bindings.exprType(for: receiver))
        let direct = driver.callChecker.getCollectionElementType(receiverType, sema: sema, interner: interner)
        let fallback = driver.callChecker.collectionFallbackElementType(receiverID: receiver, sema: sema, interner: interner)
        let entryCandidates = sema.symbols.lookupAll(fqName: names.kotlinCollectionsMapEntryFQName)
        let interface = entryCandidates.first { sema.symbols.symbol($0)?.kind == .interface }
        if factory {
            #expect(interface == nil)
            let callable = try #require(entryCandidates.first { sema.symbols.symbol($0)?.kind == .function })
            #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == callable }.count == 1)
        }
        if canonical || (imported && !factory) {
            // The imported bare compatibility shell is also an actual
            // interface when no authored nested Entry exists.
            let owner = try #require(interface)
            let expected = sema.types.make(.classType(ClassType(classSymbol: owner,
                args: [.out(sema.types.intType), .out(sema.types.stringType)], nullability: .nonNull)))
            #expect(direct == expected)
            #expect(fallback == expected)
        } else {
            #expect(interface == nil)
            let pair = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "Pair"].map(interner.intern)))
            #expect(sema.symbols.symbol(pair)?.kind == .class)
            let expected = sema.types.make(.classType(ClassType(classSymbol: pair,
                args: [.invariant(sema.types.intType), .invariant(sema.types.stringType)], nullability: .nonNull)))
            // Preserve the separate existing absence paths, not the fabrications.
            #expect(direct == expected)
            #expect(fallback == sema.types.anyType)
        }
        if !canonical {
            let invalid = context("""
                package client
                fun missing(m: Map<Int,String>) = m.map { it.key }
                fun missingEntries(m: Map<Int,String>) = m.entries
                """)
            try CompilerTestSupport.runSema(invalid)
            // Imported compatibility shells can supply entries, but neither
            // test-only Map declaration supplies an actual map transform.
            #expect(invalid.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-0024" && $0.message.contains("map")
            })
        }
    }
}
#endif
