@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// KUU-1362: `Map<K, V>` is not an `Iterable` in Kotlin. Iterable/Collection-only
/// members must be rejected in Sema (unresolved member) instead of binding a
/// result type with no callee and lowering to an undefined symbol (LINK-0001)
/// or a wrong runtime bridge. The issue's minimal repro was
/// `mapOf("a" to 1, "b" to null).filterNotNull()`, which kotlinc rejects with
/// `unresolved reference`; the same phantom-claim class covered fold/first/
/// groupBy/zip/requireNoNulls/... on a Map receiver.
@Suite
struct MapMemberAvailabilityTests {
    @Test
    func iterableOnlyMembersAreRejectedOnMapReceiver() throws {
        let expressions = [
            "m.filterNotNull()",
            "m.filterNotNullTo(mutableListOf())",
            "m.filterIsInstance<Any>()",
            "m.fold(0) { acc, e -> acc }",
            "m.first()",
            "m.last()",
            "m.singleOrNull()",
            "m.distinct()",
            "m.withIndex().toList()",
            "m.mapIndexed { i, _ -> i }",
            "m.forEachIndexed { i, _ -> println(i) }",
            "m.groupBy { it.value }",
            "m.partition { it.value > 0 }",
            "m.zip(listOf(1))",
            "m.unzip()",
            "m.takeWhile { it.value > 0 }",
            "m.dropWhile { it.value > 0 }",
            "m.joinToString(\",\")",
            "m.shuffled()",
            "m.reversed()",
            "m.toCollection(mutableListOf())",
            "m.toMutableList()",
            "m.toTypedArray()",
            "m.requireNoNulls()",
            "m.sumOf { it.value }",
            "m.indexOfFirst { it.value > 0 }",
            "m.containsAll(listOf(1))",
            "m.elementAt(0)",
            "m.find { it.value > 0 }",
        ]
        let sources = expressions.enumerated().map { index, expression in
            """
            package rejected\(index)
            fun probe(m: Map<String, Int?>, mm: MutableMap<String, Int?>) {
                \(expression)
            }
            """
        }
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for (index, path) in paths.enumerated() {
                let errors = diagnosticsForPath(path, in: ctx).filter { $0.severity == .error }
                #expect(!errors.isEmpty, "Expected rejection of \(expressions[index])")
                #expect(
                    errors.contains { $0.code == "KSWIFTK-SEMA-0024" || $0.code == "KSWIFTK-SEMA-0003"
                        || $0.code == "KSWIFTK-TYPE-0001" },
                    "Expected member/overload diagnostic for \(expressions[index]), got \(errors)"
                )
            }
        }
    }

    @Test
    func validMapOperationsRemainAvailable() throws {
        let source = """
        import kotlin.collections.onEach
        import kotlin.collections.onEach as observeEntries

        fun probe(m: Map<String, Int?>, mm: MutableMap<String, Int?>, projected: Map<String, out Int?>, star: Map<String, *>) {
            val filtered: Map<String, Int?> = m.filter { it.value != null }
            val byKey = m.filterKeys { it.isNotEmpty() }
            val byValue = m.filterValues { it == null }
            val mapped: List<Int> = m.mapNotNull { it.value }
            val keys = m.mapKeys { it.key + "!" }
            val values = m.mapValues { it.value ?: 0 }
            val anyHit: Boolean = m.any { it.value != null }
            val allHit: Boolean = m.all { it.value != null }
            val noneHit: Boolean = m.none { it.value != null }
            val count: Int = m.count()
            val hasA: Boolean = m.contains("a")
            val hasKey: Boolean = m.containsKey("a")
            val hasValue: Boolean = m.containsValue(1)
            val got: Int? = m.get("a")
            val gotValue: Int? = m.getValue("a")
            val projectedValue: Int? = projected.getValue(key = "a")
            val starValue: Any? = star.getValue(key = "a")
            val gotDefault: Int? = m.getOrDefault("a", 0)
            val gotElse: Int? = m.getOrElse("a") { 0 }
            val iterated = m.iterator()
            m.forEach { println(it.key) }
            val same: Map<String, Int?> = m.onEach(action = { println(it.key) })
            val sameThroughAlias: Map<String, Int?> = m.observeEntries(action = { println(it.value) })
            val asSeq = m.asSequence()
            val asIter = m.asIterable()
            val list = m.toList()
            val mapCopy = m.toMap()
            val mutableCopy = m.toMutableMap()
            val notEmpty: Boolean = m.isNotEmpty()
            val nullOrEmpty: Boolean = m.isNullOrEmpty()
            val flat: List<Int> = m.flatMap { listOf(it.value ?: 0) }
            val toDest = m.mapTo(mutableListOf()) { it.key }
            val filterDest = m.filterTo(mutableMapOf()) { it.value != null }
            val flatDest = m.flatMapTo(mutableListOf()) { listOf(it.value ?: 0) }
            val firstNN = m.firstNotNullOfOrNull { it.value }
            val biggest = m.maxByOrNull { it.value ?: 0 }
            val plus = m + ("c" to 3)
            val minus = m - "a"
            mm.putAll(m)
            val orPut = mm.getOrPut("z") { 0 }
            val removed = mm.remove("a")
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Expected valid Map calls: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let userFile = try #require(ctx.sourceManager.fileIDs().first { ctx.sourceManager.origin(of: $0) == .user })
        let valueCalls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  range.start.file == userFile,
                  ctx.interner.resolve(name) == "getValue"
            else { return nil }
            return id
        }
        #expect(valueCalls.count == 3)
        for call in valueCalls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "getValue"])
            #expect(binding.parameterMapping == [0: 0])
        }
        let observers = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  range.start.file == userFile,
                  ["onEach", "observeEntries"].contains(ctx.interner.resolve(name))
            else { return nil }
            return id
        }
        #expect(observers.count == 2)
        for observer in observers {
            let callee = try #require(sema.bindings.callBinding(for: observer)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "onEach"])
            #expect(sema.symbols.isSourceBackedSymbol(callee))
            #expect(symbol.flags.contains(.inlineFunction))
        }
    }

    @Test
    func defaultImportedMapOnEachSelectsSourceDeclaration() throws {
        let ctx = try semaContext(from: """
        fun probe(m: Map<String, Int?>): Map<String, Int?> = m.onEach(action = { println(it.key) })
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let userFile = try #require(ctx.sourceManager.fileIDs().first { ctx.sourceManager.origin(of: $0) == .user })
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  range.start.file == userFile, ctx.interner.resolve(name) == "onEach"
            else { return nil }
            return id
        }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let callee = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "onEach"])
        #expect(sema.symbols.isSourceBackedSymbol(callee))
        #expect(symbol.flags.contains(.inlineFunction))
    }
}

@Suite
struct MapEntrySourceContractTests {
    @Test(arguments: [(false, "empty"), (true, "empty"), (true, "symbol"),
                      (true, "nominal"), (true, "both")])
    func importedMapEntryDoesNotAllocateUnusedLegacyBinders(importedEntry: Bool, entryMetadata: String) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let pkg = phase.ensurePackage(path: ["kotlin", "collections"], symbols: symbols, interner: interner)
        let mapPath = pkg + [interner.intern("Map")]
        let entryPath = mapPath + [interner.intern("Entry")]
        let mutableMapPath = pkg + [interner.intern("MutableMap")]
        func importedOwner(_ path: [InternedString], variances: [TypeVariance]) throws -> (SymbolID, [SymbolID]) {
            let owner = symbols.define(
                kind: .interface, name: try #require(path.last), fqName: path,
                declSite: nil, visibility: .public, flags: [.importedLibrary]
            )
            let parameters = ["Key", "Value"].map { name -> SymbolID in
                let id = interner.intern(name)
                let parameter = symbols.define(
                    kind: .typeParameter, name: id, fqName: path + [id],
                    declSite: nil, visibility: .private, flags: [.importedLibrary]
                )
                symbols.setParentSymbol(owner, for: parameter)
                return parameter
            }
            types.setNominalTypeParameterSymbols(parameters, for: owner)
            types.setNominalTypeParameterVariances(variances, for: owner)
            return (owner, parameters)
        }
        let (map, mapBinders) = try importedOwner(mapPath, variances: [.invariant, .out])
        let (mutableMap, _) = try importedOwner(mutableMapPath, variances: [.invariant, .invariant])
        let declaredEntry = importedEntry ? try importedOwner(entryPath, variances: [.out, .out]) : nil
        let (mutableEntry, mutableBinders) = try importedOwner(
            mutableMapPath + [interner.intern("MutableEntry")], variances: [.invariant, .invariant]
        )
        let marker = try importedOwner(pkg + [interner.intern("Marker")], variances: [.invariant, .out]).0
        let markerArguments: [TypeArg] = [.invariant(types.stringType), .out(types.intType)]
        symbols.setDirectSupertypes([marker], for: mutableEntry)
        types.setNominalDirectSupertypes([marker], for: mutableEntry)
        symbols.setSupertypeTypeArgs(markerArguments, for: mutableEntry, supertype: marker)
        types.setNominalSupertypeTypeArgs(markerArguments, for: mutableEntry, supertype: marker)
        let declaredArguments: [TypeArg] = mutableBinders.map {
            .invariant(types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
        }
        let legacyArguments: [TypeArg] = mutableBinders.map {
            .out(types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull))))
        }
        if let (entry, _) = declaredEntry {
            if entryMetadata == "symbol" || entryMetadata == "both" {
                symbols.setDirectSupertypes([marker, entry], for: mutableEntry)
                symbols.setSupertypeTypeArgs(declaredArguments, for: mutableEntry, supertype: entry)
            }
            if entryMetadata == "nominal" || entryMetadata == "both" {
                types.setNominalDirectSupertypes([marker, entry], for: mutableEntry)
                types.setNominalSupertypeTypeArgs(declaredArguments, for: mutableEntry, supertype: entry)
            }
        }
        var previousEntryBinders: [SymbolID]?
        for _ in 0 ..< 2 {
            let mapParameters = try #require(phase.registerSyntheticMapEntryResiduals(
                symbols: symbols, types: types, interner: interner,
                kotlinCollectionsPkg: pkg, bundledIndex: .empty
            ))
            #expect([mapParameters.0, mapParameters.1] == mapBinders)
            #expect(types.nominalTypeParameterSymbols(for: map) == mapBinders)
            let entry = try #require(symbols.lookupNominal(fqName: entryPath))
            let entryBinders = types.nominalTypeParameterSymbols(for: entry)
            let legacy = ["K", "V"].flatMap { symbols.lookupAll(fqName: mapPath + [interner.intern($0)]) }
            if let (declared, parameters) = declaredEntry {
                #expect(entry == declared && entryBinders == parameters)
                #expect(legacy.isEmpty)
            } else {
                #expect(legacy.count == 2 && entryBinders == legacy)
                #expect(symbols.isSyntheticStubSymbol(entry))
            }
            #expect(symbols.parentSymbol(for: entry) == map)
            #expect(symbols.parentSymbol(for: mutableEntry) == mutableMap)
            #expect(types.nominalTypeParameterSymbols(for: mutableEntry) == mutableBinders)
            #expect(Set(symbols.directSupertypes(for: mutableEntry)) == Set([marker, entry]))
            #expect(Set(types.directNominalSupertypes(for: mutableEntry)) == Set([marker, entry]))
            #expect(symbols.supertypeTypeArgs(for: mutableEntry, supertype: marker) == markerArguments)
            #expect(types.nominalSupertypeTypeArgs(for: mutableEntry, supertype: marker) == markerArguments)
            let expectedArguments = entryMetadata == "empty" ? legacyArguments : declaredArguments
            #expect(symbols.supertypeTypeArgs(for: mutableEntry, supertype: entry) == expectedArguments)
            #expect(types.nominalSupertypeTypeArgs(for: mutableEntry, supertype: entry) == expectedArguments)
            #expect(Set(entryBinders).isDisjoint(with: mapBinders))
            if let previousEntryBinders {
                #expect(entryBinders == previousEntryBinders)
            }
            previousEntryBinders = entryBinders
        }
    }

    @Test
    func entryAndGettersAreOwnedByBundledSource() throws {

        let ctx = try semaContext(
            from: ["fun key(entry: Map.Entry<String, Int>): String = entry.key"],
            emit: .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fq = ["kotlin", "collections", "Map", "Entry"].map(ctx.interner.intern)
        let entry = try #require(sema.symbols.lookup(fqName: fq))
        #expect(sema.types.nominalTypeParameterSymbols(for: entry).count == 2)
        #expect(sema.types.nominalTypeParameterVariances(for: entry) == [.out, .out])
        for path in [fq, fq + [ctx.interner.intern("key")], fq + [ctx.interner.intern("value")]] {
            let symbol = try #require(sema.symbols.lookup(fqName: path))
            #expect(sema.symbols.symbol(symbol)?.flags.contains(.importedLibrary) == false)
            #expect(sema.symbols.isSourceBackedSymbol(symbol))
            #expect(sema.symbols.symbol(symbol)?.flags.contains(.synthetic) == false)
            #expect(sema.symbols.externalLinkName(for: symbol) == nil)
        }
    }

    /// KUU-4304: a root-package `Map.Entry` must not shadow the
    /// default-imported `kotlin.collections.Map.Entry` inside named
    /// packages — the same ordering bug as the `Number` supertype case, but
    /// through the qualified-name path used by both supertype and signature
    /// type resolution.
    @Test
    func rootPackageMapEntryDoesNotShadowKotlinCollectionsEntry() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(
            from: [
            """
            class Map {
                open class Entry
            }
            """,
            """
            package shadowed
            abstract class Impl : Map.Entry<String, Int>
            fun takes(entry: Map.Entry<String, Int>): Map.Entry<String, Int> = entry
            """,
        ],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let interner = ctx.interner
        let kotlinEntry = try #require(sema.symbols.lookup(fqName: [
            "kotlin", "collections", "Map", "Entry",
        ].map(interner.intern)))
        let rootEntry = try #require(sema.symbols.lookup(fqName: [
            "Map", "Entry",
        ].map(interner.intern)))
        let impl = try #require(sema.symbols.lookup(fqName: [
            "shadowed", "Impl",
        ].map(interner.intern)))
        #expect(sema.symbols.directSupertypes(for: impl).contains(kotlinEntry))
        #expect(!sema.symbols.directSupertypes(for: impl).contains(rootEntry))
    }

    @Test
    func nestedInterfaceBoundResolvesImportAlias() throws {
        let sources = [
            "package bounds; interface Base",
            """
            import bounds.Base as Limit
            interface Host { interface Child<T : Limit> { val value: T } }
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let child = try #require(ctx.symbol("Host.Child"))
        let parameter = try #require(sema.types.nominalTypeParameterSymbols(for: child).first)
        let bounds = sema.symbols.typeParameterUpperBounds(for: parameter)
        #expect(bounds.count == 1)
        let bound = try #require(bounds.first)
        guard case let .classType(type) = sema.types.kind(of: bound) else {
            Issue.record("Expected a resolved nominal bound")
            return
        }
        #expect(sema.symbols.symbol(type.classSymbol)?.fqName == ["bounds", "Base"].map(ctx.interner.intern))
    }
}

/// KUU-4330: Map members admitted by the synthetic collection fallback
/// (`containsKey`/`containsValue`/`getValue`/`getOrDefault`/`getOrElse`/
/// `getOrPut`) bound without checking arguments against their real `K`/`V`
/// parameter signatures, so calls like `map.containsValue(2..4)` compiled
/// even though kotlinc rejects them. These tests pin the kotlinc-parity
/// rejections and the still-valid calls (verified against kotlinc:
/// `getOrDefault(1, 2)` infers `V = Any`, and `putAll` has an
/// `Iterable<Pair>` overload).
@Suite
struct MapFallbackArgumentConformanceTests {
    @Test
    func mismatchedKeyAndValueArgumentsAreRejected() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val map = mutableMapOf(1 to "a", 2 to "b")
            println(map.contains(2..4))
            println(map.containsKey("x"))
            println(map.containsValue(2..4))
            println(map.containsValue(1))
            println(map.getValue(2..4))
            println(map.getValue("x"))
            println(map.getOrElse(2..4) { "d" })
            println(map.getOrElse("x") { "d" })
            println(map.getOrDefault(2..4, "x"))
            println(map.getOrDefault("x", "y"))
            println(map.getOrPut(2..4) { "d" })
            println(map.putAll("x"))
            println(map.plus("x"))
            println(map.plus(1))
        }
        """, expecting: [.error(count: 14)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 14, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func conformingKeyValueAndCollectionArgumentsStillResolve() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val map = mutableMapOf(1 to "a", 2 to "b")
            val longMap = mutableMapOf(1L to "a")
            println(map.contains(1))
            println(map.containsKey(2))
            println(map.containsValue("a"))
            println(map.getValue(1))
            println(map.getValue(2))
            println(longMap.getValue(1))
            println(map.getOrElse(1) { "d" })
            println(map.getOrElse(3) { "d" })
            println(map.getOrDefault(1, "x"))
            println(map.getOrDefault(3, "x"))
            println(map.getOrPut(3) { "c" })
            println(map.putAll(mapOf(3 to "c")))
            println(map.putAll(mutableMapOf(4 to "d")))
            println(map.putAll(listOf(5 to "e")))
            println(map.plus(3 to "c"))
            println(map.plus(mapOf(3 to "c")))
            println(map.plus(listOf(3 to "c")))
            println(map.plus(sequenceOf(3 to "c")))
            println(map.minus(1))
            println(map.minus(listOf(1)))
            println(map.minus(arrayOf(1)))
            println(map.minus(sequenceOf(1)))
            println(map.getOrElse(key = 1) { "d" })
            println(map.getOrDefault(defaultValue = "x", key = 1))
            val fallback: () -> String = { "f" }
            println(map.getOrElse(1, fallback))
            // kotlinc accepts these: V/K widen to Any through inference.
            println(map.getOrDefault(1, 2))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

/// KSP-956: non-empty mapOf calls must use the fixed-Pair or vararg overload
/// selected by arity, while both overloads keep the shared collection lowering.
@Suite
struct MapOfOverloadResolutionTests {
    @Test
    func testSinglePairUsesFixedArityOverload() throws {
        let ctx = try semaContext(from: """
        fun probe() {
            val pair: Pair<String, Int> = Pair<String, Int>("key", 1)
            val singleton = mapOf(pair)
            val multiple = mapOf(pair, pair)
            println(singleton.size + multiple.size)
        }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let mapCalls = ast.arena.exprs.indices.compactMap { rawID -> ExprID? in
            let exprID = ExprID(rawValue: Int32(rawID))
            guard let range = ast.arena.exprRange(exprID),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  case let .call(callee, _, args, _) = ast.arena.expr(exprID),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  name == ctx.interner.intern(WellKnownCollectionFactory.mapOf.simpleName)
            else {
                return nil
            }
            return (args.count == 1 || args.count == 2) ? exprID : nil
        }
        #expect(mapCalls.count == 2)

        let singlePairCall = try #require(mapCalls.first { exprID in
            guard case let .call(_, _, args, _) = ast.arena.expr(exprID) else { return false }
            return args.count == 1
        })
        let multiplePairCall = try #require(mapCalls.first { exprID in
            guard case let .call(_, _, args, _) = ast.arena.expr(exprID) else { return false }
            return args.count == 2
        })

        let singleBinding = try #require(sema.bindings.callBinding(for: singlePairCall))
        let singleSignature = try #require(sema.symbols.functionSignature(for: singleBinding.chosenCallee))
        #expect(singleSignature.valueParameterIsVararg == [false])
        #expect(singleBinding.parameterMapping == [0: 0])

        let multipleBinding = try #require(sema.bindings.callBinding(for: multiplePairCall))
        let multipleSignature = try #require(sema.symbols.functionSignature(for: multipleBinding.chosenCallee))
        #expect(multipleSignature.valueParameterIsVararg == [true])
        #expect(multipleBinding.parameterMapping == [0: 0, 1: 0])
        #expect(singleBinding.chosenCallee != multipleBinding.chosenCallee)
    }

    /// Regression: an explicit type argument on the vararg `mapOf<K, V>(...)`
    /// overload must be treated as authoritative rather than folded into the
    /// same lub/glb bound pool as the vararg elements' own types. Each `Pair`
    /// argument here upcasts to `Pair<Any?, Number?>` on its own (`Pair` is
    /// declared `out A, out B`), but combining the explicit `Number?` bound
    /// with the elements' actual types (`Int`, `Nothing?`) through `lub()`
    /// used to widen the candidate to `Any?` and report a spurious
    /// "Conflicting bounds for type variable" error (KSWIFTK-TYPE-0001).
    @Test
    func testExplicitTypeArgsAllowVarargPairUpcast() throws {
        let ctx = try semaContext(from: """
        fun probe() {
            val projected: Map<Any?, Number?> = mapOf<Any?, Number?>("a" to 1, null to null)
            println(projected)
        }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
    }
}

@Suite
struct MapFactorySpreadInferenceTests {
    @Test(arguments: ["linkedMapOf", "mutableMapOf", "hashMapOf", "mapOf"])
    func spreadRetainsPairKeyAndValueTypes(factory: String) throws {
        let source = """
        class Desc(val number: Int?, val fullName: String)

        fun f(): String? {
            val usage = \(factory)(*arrayOf(Desc(null, "x") to 0))
            return usage.iterator().next().key.fullName
        }

        fun mapped(): Int {
            val descs = listOf(Desc(null, "x"))
            val usage = \(factory)(*descs.map { it to 0 }.toTypedArray())
            for ((d, n) in usage) {
                val name: String = d.fullName
                return n + name.length
            }
            return 0
        }

        fun mixed(): Int {
            val pairs: Array<out Pair<Desc, Int>> = arrayOf(Desc(null, "x") to 0)
            val usage = \(factory)(Desc(1, "y") to 1, *pairs, Desc(2, "z") to 2)
            val key: Desc = usage.iterator().next().key
            val value: Int = usage.iterator().next().value
            return value + key.fullName.length
        }

        fun direct(): String = \(factory)(Desc(null, "x") to 0).iterator().next().key.fullName
        fun stringKeys(): Int = \(factory)(*arrayOf("x" to 0)).iterator().next().key.length
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let desc = try #require(ctx.symbol("Desc"))
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(name) == factory
        }
        #expect(calls.count == 5)
        for call in calls.prefix(4) {
            let type = try #require(sema.bindings.exprType(for: call))
            guard case let .classType(map) = sema.types.kind(of: type),
                  map.args.count == 2,
                  let key = projectedType(map.args[0]),
                  let value = projectedType(map.args[1]),
                  case let .classType(keyClass) = sema.types.kind(of: key)
            else {
                Issue.record("Expected a map with concrete key/value types: \(sema.types.kind(of: type))")
                continue
            }
            #expect(keyClass.classSymbol == desc)
            #expect(value == sema.types.intType)
        }
    }

    private func projectedType(_ argument: TypeArg) -> TypeID? {
        switch argument {
        case let .invariant(type), let .in(type), let .out(type): type
        case .star: nil
        }
    }
}

/// `map[wrongKey] = v` / `map[wrongKey] += v` must be rejected at compile time
/// instead of falling through to the built-in array fallback and panicking at
/// runtime (KUU-3667). A receiver with no indexed `set` convention at all is
/// rejected the same way.
@Suite
struct MapIndexedWriteKeyTypeTests {
    @Test(arguments: [
        // `get`/`set` candidates exist but reject the mismatched key type.
        "fun probe() { val m = hashMapOf(\"a\" to \"b\"); m[1] = \"c\" }",
        "fun probe() { val m = hashMapOf(\"a\" to \"b\"); m[1] += \"c\" }",
        "fun probe() { val m = mutableMapOf(1 to \"b\"); m[\"k\"] = \"c\" }",
        "fun probe() { val m = HashMap<String, String>(); m[1] = \"B\" }",
        "fun probe() { val m = HashMap<String, String>(); m[1] += \"B\" }",
        // A receiver with no indexed set convention at all must not reach the
        // raw array write path either (kotlinc: no set method providing array
        // access).
        "fun probe() { val p = 1 to \"a\"; p[0] = 2 }",
        "fun probe() { class Box(var v: Int); val b = Box(1); b[0] = 2 }",
        "fun probe() { class Box(var v: Int); val b = Box(1); b[0] += 2 }",
    ])
    func wrongKeyTypeOrMissingSetIsRejected(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    /// All of these writes satisfy the indexed `set` convention's parameter
    /// types — MutableMap.set resolves the map writes, while arrays and
    /// mutable lists keep their member/intrinsic `set` path.
    @Test
    func matchingKeyTypeAndArrayWritesAreAccepted() throws {
        let ctx = try semaContext(from: """
        fun probe() {
            val m = hashMapOf("a" to "b"); m["a"] = "c"; m["a"] += "d"
            val mm = mutableMapOf("a" to "b"); mm["a"] = "c"
            val a = intArrayOf(1); var i = 0; a[i] = 2; a[0] += 3
            val l = mutableListOf(1); l[0] = 2; l[0] += 3
            val arr = arrayOf(1, 2); arr[1] += 4
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
