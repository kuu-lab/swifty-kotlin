@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct MutableMapMemberSourceContractTests {
    @Test(arguments: [false, true])
    func allSevenMembersHaveCanonicalSourceOwnership(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: ["""
        fun probe(map: MutableMap<String, Int>, from: Map<out String, Int>) {
            val entries: MutableSet<MutableMap.MutableEntry<String, Int>> = map.entries
            val keys: MutableSet<String> = map.keys
            val values: MutableCollection<Int> = map.values
            val previous: Int? = map.put("key", 1)
            map.putAll(from = from)
            val removed: Int? = map.remove("key")
            map.clear()
        }
        """],
            emit: useArtifact ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ownerName = ["kotlin", "collections", "MutableMap"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookup(fqName: ownerName))
        let membersToCheck = ["entries", "keys", "values", "put", "putAll", "remove", "clear"]
        for name in membersToCheck {
            let members = sema.symbols.lookupAll(fqName: ownerName + [ctx.interner.intern(name)]).filter {
                sema.symbols.parentSymbol(for: $0) == owner
            }
            #expect(members.count == 1, "Duplicate MutableMap.\(name)")
            let member = try #require(members.first)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.symbol(member)?.flags.contains(.importedLibrary) == useArtifact)
            if !useArtifact {
                #expect(sema.symbols.symbol(member)?.flags.contains(.synthetic) == false)
                let file = try #require(sema.symbols.sourceFileID(for: member))
                #expect(ctx.sourceManager.path(of: file) == "__bundled_kotlin/collections/MutableMap.kt")
            }
        }
        let ast = try #require(ctx.ast)
        var calls = Set<String>()
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  !ctx.sourceManager.path(of: range.start.file).hasPrefix("__bundled_"),
                  case let .memberCall(_, name, _, _, _) = expr,
                  ["put", "putAll", "remove", "clear"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            if ctx.interner.resolve(name) == "remove" {
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.symbols.functionSignature(for: binding.chosenCallee)?.parameterTypes.count == 1)
            }
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            calls.insert(ctx.interner.resolve(name))
        }
        #expect(calls == Set(["put", "putAll", "remove", "clear"]))
    }

    @Test(arguments: [false, true])
    func putAllAcceptsCustomMapAndPreservesGenericSuperDispatch(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: ["""
        class Input : AbstractMap<String, Int>() {
            override val entries: Set<Map.Entry<String, Int>> get() = emptySet()
        }
        abstract class Target : AbstractMutableMap<String, Int>() {
            override fun putAll(from: Map<out String, Int>) { super.putAll(from) }
        }
        fun probe(map: MutableMap<Any, Int>, target: Target) {
            map.putAll(Input())
            target.putAll(Input())
        }
        """],
            emit: useArtifact ? .executable : .kirDump,
            includeStdlib: true,
            allowDefaultStdlibLibrary: useArtifact
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var owners = Set<String>()
        for (index, expr) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id),
                  !ctx.sourceManager.path(of: range.start.file).hasPrefix("__bundled_"),
                  case let .memberCall(_, name, _, _, _) = expr,
                  ctx.interner.resolve(name) == "putAll",
                  let binding = sema.bindings.callBinding(for: id),
                  let owner = sema.symbols.parentSymbol(for: binding.chosenCallee),
                  let symbol = sema.symbols.symbol(owner)
            else { continue }
            owners.insert(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(owners == Set(["kotlin.collections.MutableMap", "kotlin.collections.AbstractMutableMap", "Target"]))
    }
}

@Suite
struct MutableListDispatchContractTests {
    @Test
    func sourceMembersKeepStableBridgeSlots() throws {
        let ctx = try semaContext(from: """
        fun probe(list: MutableList<Int>) = list.listIterator()
        fun <T> asIterable(list: MutableList<T>): MutableIterable<T> = list
        fun <T> iterator(list: MutableList<T>): MutableIterator<T> = list.iterator()
        fun <T> MutableIterable<T>.firstMutable(): T = iterator().next()
        fun <T> inheritedExtension(list: MutableList<T>): T = list.firstMutable()
        abstract class Derived<T> : AbstractMutableList<T>()
        fun <T> inheritedGeneric(list: Derived<T>): MutableIterable<T> = list
        """, frontendFlags: ["jobs=2"], includeStdlib: true)
        try #require(!ctx.diagnostics.hasError, "\(ctx.errorDiagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "collections", "MutableList"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        let collection = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "collections", "MutableCollection"].map(ctx.interner.intern)))
        let list = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "collections", "List"].map(ctx.interner.intern)))
        let iterable = try #require(sema.symbols.lookupNominal(fqName: ["kotlin", "collections", "MutableIterable"].map(ctx.interner.intern)))
        #expect(Set(sema.symbols.directSupertypes(for: owner)) == [list, collection])
        #expect(sema.symbols.directSupertypes(for: collection).contains(iterable))
        let listOfInt = sema.types.make(.classType(ClassType(classSymbol: owner, args: [.invariant(sema.types.intType)], nullability: .nonNull)))
        let iterableOfInt = sema.types.make(.classType(ClassType(classSymbol: iterable, args: [.invariant(sema.types.intType)], nullability: .nonNull)))
        let iterableOfString = sema.types.make(.classType(ClassType(classSymbol: iterable, args: [.invariant(sema.types.stringType)], nullability: .nonNull)))
        #expect(sema.types.isSubtype(listOfInt, iterableOfInt))
        #expect(!sema.types.isSubtype(listOfInt, iterableOfString))
        let layout = try #require(sema.symbols.nominalLayout(for: owner))
        let slots: [(String, Int)] = [
            ("subList", 2), ("set", 2), ("add", 1), ("add", 2),
            ("addAll", 1), ("addAll", 2), ("removeAt", 1), ("remove", 1),
            ("clear", 0), ("removeAll", 1), ("retainAll", 1),
            ("listIterator", 0), ("listIterator", 1),
        ]
        for (slot, (name, arity)) in slots.enumerated() {
            let member = try #require(sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes.count == arity
            })
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.symbol(member)?.flags.contains(.synthetic) == false)
            #expect(layout.vtableSlots[member] == slot, "\(name)/\(arity) must use slot \(slot)")
        }
        try assertImportedCollectionGraph(ctx: ctx, sema: sema)
    }

    private func assertImportedCollectionGraph(ctx: CompilationContext, sema: SemaModule) throws {
        let ownerNames = Set(["Iterable", "MutableIterable", "Collection", "MutableCollection", "List", "MutableList", "Iterator", "MutableIterator", "ListIterator", "MutableListIterator"].map { "kotlin.collections.\($0)" })
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "CollectionGraph",
            interner: ctx.interner, functionLinkNames: [:], includeNonPublic: true,
            includeSynthetic: false, includeSyntheticNominalAnchors: true,
            includePrecomputedStdlibSynthesis: true
        ).filter { record in
            ownerNames.contains(record.fqName)
                || (record.fqName.hasSuffix(".iterator") && ownerNames.contains(String(record.fqName.dropLast(".iterator".count))))
        }
        let metadata = encoder.serializeCompactIndexed(records)
        let decoded = MetadataDecoder().decode(metadata)
        let mutableListRecord = try #require(decoded.first { $0.fqName == "kotlin.collections.MutableList" })
        try #require(mutableListRecord.nominalSupertypeSignatures.count == 2)
        #expect(mutableListRecord.nominalSupertypeSignatures[0].hasPrefix("Lkotlin.collections.List<"))
        #expect(mutableListRecord.nominalSupertypeSignatures[1].hasPrefix("Lkotlin.collections.MutableCollection<"))

        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }
        let target = ctx.options.target
        let manifest = """
        {"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"CollectionGraph","kotlinLanguageVersion":"2.4.20","target":"\(target.arch)-\(target.vendor)-\(target.os)","metadata":"metadata.bin"}
        """
        try manifest.write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: directory.appendingPathComponent("metadata.bin"))
        let input = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let importedContext = makeCompilationContext(inputs: [input], searchPaths: [directory.path], includeStdlib: false)
        let metadataOnly = makeSemaModule()
        metadataOnly.types.symbolTable = metadataOnly.symbols
        let phase = DataFlowSemaPhase()
        let importedWork = phase.loadImportedLibrarySymbols(
            options: importedContext.options, symbols: metadataOnly.symbols, types: metadataOnly.types,
            diagnostics: metadataOnly.ctx.diagnostics, interner: metadataOnly.interner,
            importedInlineFunctions: metadataOnly.ctx.importedInlineFunctions
        )
        phase.applyImportedLibraryDeferredWork(importedWork, symbols: metadataOnly.symbols, types: metadataOnly.types,
            diagnostics: metadataOnly.ctx.diagnostics, interner: metadataOnly.interner, bundledIndex: .empty)
        func metadataSymbol(_ name: String) throws -> SymbolID {
            try #require(metadataOnly.symbols.lookupNominal(fqName: ["kotlin", "collections", name].map(metadataOnly.interner.intern)))
        }
        let metadataList = try metadataSymbol("List")
        let metadataCollection = try metadataSymbol("MutableCollection")
        let metadataOwner = try metadataSymbol("MutableList")
        phase.patchImportedMutableListSupertypes(symbols: metadataOnly.symbols, types: metadataOnly.types, interner: metadataOnly.interner)
        #expect(metadataOnly.symbols.directSupertypes(for: metadataOwner) == [metadataList, metadataCollection])
        #expect(!metadataOnly.ctx.diagnostics.hasError)

        _ = importedContext.sourceManager.addFile(path: input, contents: Data("""
        fun <T> asIterable(list: MutableList<T>): MutableIterable<T> = list
        fun <T> iterator(list: MutableList<T>): MutableIterator<T> = list.iterator()
        """.utf8))
        try runSema(importedContext)
        try #require(!importedContext.diagnostics.hasError, "\(importedContext.errorDiagnostics)")
        let imported = try #require(importedContext.sema)
        func importedSymbol(_ name: String) throws -> SymbolID {
            try #require(imported.symbols.lookupNominal(fqName: ["kotlin", "collections", name].map(importedContext.interner.intern)))
        }
        let list = try importedSymbol("List")
        let collection = try importedSymbol("MutableCollection")
        let iterable = try importedSymbol("MutableIterable")
        let owner = try importedSymbol("MutableList")
        let parameter = try #require(imported.types.nominalTypeParameterSymbols(for: owner).first)
        // Ordinary metadata already provides the authoritative binder. A bare
        // bootstrap E must not appear as an extra unowned type parameter.
        let legacyBinder = ["kotlin", "collections", "MutableList", "E"].map(importedContext.interner.intern)
        #expect(imported.symbols.lookupAll(fqName: legacyBinder).allSatisfy { $0 == parameter })
        let parameterType = imported.types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nonNull)))
        #expect(imported.symbols.symbol(owner)?.flags.contains(.importedLibrary) == true)
        #expect(Set(imported.symbols.directSupertypes(for: owner)) == [list, collection])
        for supertype in [list, collection] {
            #expect(imported.types.nominalSupertypeTypeArgs(for: owner, supertype: supertype) == [.invariant(parameterType)])
        }
        #expect(imported.symbols.directSupertypes(for: collection).contains(iterable))
        let listType = imported.types.make(.classType(ClassType(classSymbol: owner, args: [.invariant(imported.types.intType)], nullability: .nonNull)))
        let iterableType = imported.types.make(.classType(ClassType(classSymbol: iterable, args: [.invariant(imported.types.intType)], nullability: .nonNull)))
        #expect(imported.types.isSubtype(listType, iterableType))
        let ast = try #require(importedContext.ast)
        let iteratorCall = try #require(memberCallExprIDs(named: "iterator", in: ast, interner: importedContext.interner).first)
        let binding = try #require(imported.bindings.callBinding(for: iteratorCall))
        #expect(imported.symbols.parentSymbol(for: binding.chosenCallee) == iterable)
    }

    @Test
    func bulkOverridesMatchNestedGenericInterfaceParameters() throws {
        let ctx = try semaContext(from: """
        abstract class BulkList : AbstractMutableList<Int>() {
            override fun addAll(elements: Collection<Int>): Boolean = true
            override fun addAll(index: Int, elements: Collection<Int>): Boolean = true
            override fun removeAll(elements: Collection<Int>): Boolean = true
            override fun retainAll(elements: Collection<Int>): Boolean = true
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("BulkList"))
        let interfaceFQName = ["kotlin", "collections", "MutableList"].map(ctx.interner.intern)
        for (name, arity) in [("addAll", 1), ("addAll", 2), ("removeAll", 1), ("retainAll", 1)] {
            let interfaceMethod = try #require(sema.symbols.lookupAll(fqName: interfaceFQName + [ctx.interner.intern(name)]).first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes.count == arity
            })
            let implementation = try #require(kirFindOverrideMethod(
                for: interfaceMethod,
                in: owner,
                sema: sema,
                interner: ctx.interner
            ))
            #expect(sema.symbols.parentSymbol(for: implementation) == owner)
        }
    }

    @Test
    func removeUsesOrdinaryMemberAndExtensionSelection() throws {
        let ctx = try semaContext(from: """
        @file:Suppress("DEPRECATION_ERROR")
        abstract class ThrowingList : AbstractMutableList<Int>() {
            override fun remove(element: Int): Boolean { throw IllegalStateException("remove") }
        }
        fun probe(list: MutableList<Int>, array: ArrayList<Int>, custom: ThrowingList) {
            list.remove(1)
            list.remove(index = 1)
            list.removeAll { it == 1 }
            list.retainAll { it == 1 }
            array.remove(1)
            custom.remove(1)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let expectedOwners = [
            "list.remove(1)": "kotlin.collections.MutableList",
            "list.remove(index = 1)": "kotlin.collections",
            "list.removeAll { it == 1 }": "kotlin.collections",
            "list.retainAll { it == 1 }": "kotlin.collections",
            "array.remove(1)": "kotlin.collections.ArrayList",
            "custom.remove(1)": "ThrowingList",
        ]
        var checked = Set<String>()
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case .memberCall = expr else { continue }
            let id = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(id) else { continue }
            let source = String(ctx.sourceManager.slice(range))
            guard let expectedOwner = expectedOwners[source] else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            let owner = callee.fqName.dropLast().map(ctx.interner.resolve).joined(separator: ".")
            #expect(owner == expectedOwner)
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            checked.insert(source)
        }
        #expect(checked == Set(expectedOwners.keys))
    }
}

@Suite
struct MutableSetBulkDispatchContractTests {
    @Test
    func nonCollectionAddAllOverloadsBindToSourceExtensions() throws {
        let ctx = try semaContext(from: """
        fun probe(set: MutableSet<Int>, iterable: Iterable<Int>, sequence: Sequence<Int>, array: Array<Int>, hashSet: HashSet<Int>) {
            set.addAll(iterable)
            set.addAll(sequence)
            set.addAll(elements = array)
            hashSet.addAll(array)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var checked = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  name == ctx.interner.intern("addAll")
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(index))))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "addAll"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(!symbol.flags.contains(.synthetic))
            #expect(sema.symbols.externalLinkName(for: binding.chosenCallee) == nil)
            checked += 1
        }
        #expect(checked == 4)
    }

    @Test
    func addAllExtensionsRejectWrongElementTypesAndProjections() throws {
        let ctx = try semaContext(from: """
        fun wrongIterable(set: MutableSet<Int>, input: Iterable<String>) { set.addAll(input) }
        fun wrongArray(set: MutableSet<Int>, input: Array<String>) { set.addAll(input) }
        fun projectedArray(set: MutableSet<out Int>, input: Array<Int>) { set.addAll(input) }
        fun wrongLabel(set: MutableSet<Int>, input: Array<Int>) { set.addAll(wrong = input) }
        fun wrongSequence(set: MutableSet<Int>, input: Sequence<String>) { set.addAll(input) }
        fun projected(set: MutableSet<out Int>, input: Iterable<Int>) { set.addAll(input) }
        fun star(set: MutableSet<*>, input: Sequence<Int>) { set.addAll(input) }
        fun nullableElements(set: MutableSet<Int>, input: Iterable<Int?>) { set.addAll(input) }
        fun nullableInput(set: MutableSet<Int>, input: Sequence<Int>?) { set.addAll(input) }
        fun projectedHashSet(set: HashSet<out Int>, input: Iterable<Int>) { set.addAll(input) }
        fun starHashSet(set: HashSet<*>, input: Sequence<String>) { set.addAll(input) }
        fun nullableReceiver(set: MutableSet<Int>?, input: Iterable<Int>) { set.addAll(input) }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let hasError = ctx.diagnostics.hasError
        #expect(hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        var checked = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  name == ctx.interner.intern("addAll")
            else { continue }
            #expect(sema.bindings.exprTypes[ExprID(rawValue: Int32(index))] == sema.types.errorType)
            checked += 1
        }
        #expect(checked == 12)
    }

    @Test
    func mutableSetSlotsPreserveExistingMutationAndBulkBridges() throws {
        let ctx = try semaContext(from: """
        fun probe(set: MutableSet<Int>) {
            set.removeAll(listOf(1))
            set.retainAll(listOf(2))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "collections", "MutableSet"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookup(fqName: fqName))
        let layout = try #require(sema.symbols.nominalLayout(for: owner))
        for (slot, name) in ["add", "remove", "clear", "addAll", "removeAll", "retainAll"].enumerated() {
            let member = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern(name)]))
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.symbol(member)?.flags.contains(.synthetic) == false)
            #expect(layout.vtableSlots[member] == slot)
        }
        let ast = try #require(ctx.ast)
        var checked = Set<String>()
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["removeAll", "retainAll"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(index))))
            #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == owner)
            checked.insert(ctx.interner.resolve(name))
        }
        #expect(checked == ["removeAll", "retainAll"])
    }
}

@Suite
struct MutableCollectionDispatchContractTests {
    @Test
    func sourceMutationMembersKeepBridgeSlotsAndBindings() throws {
        let ctx = try semaContext(from: """
        fun probe(values: MutableCollection<Int>) {
            values.add(1)
            values.addAll(listOf(2))
            values.clear()
            values.remove(1)
            values.removeAll(listOf(2))
            values.retainAll(listOf(3))
            values.iterator()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ownerFQName = ["kotlin", "collections", "MutableCollection"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookup(fqName: ownerFQName))
        let layout = try #require(sema.symbols.nominalLayout(for: owner))
        let members = ["add", "addAll", "clear", "remove", "removeAll", "retainAll"]
        for (slot, name) in members.enumerated() {
            let member = try #require(sema.symbols.lookup(fqName: ownerFQName + [ctx.interner.intern(name)]))
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.symbol(member)?.flags.contains(.synthetic) == false)
            #expect(layout.vtableSlots[member] == slot)
        }
        let ast = try #require(ctx.ast)
        var bound = Set<String>()
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, _) = expr,
                  members.contains(ctx.interner.resolve(name)),
                  let binding = sema.bindings.callBinding(for: ExprID(rawValue: Int32(index))),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.fqName.dropLast().elementsEqual(ownerFQName)
            else { continue }
            bound.insert(ctx.interner.resolve(name))
        }
        #expect(bound == Set(members))
    }
}

/// KUU-4328: `ints.remove(2..4)` and `doubles.remove(1.5..2.5)` were accepted
/// in native mode while kotlinc rejects them. The member
/// `MutableCollection.remove(element: E)` correctly rejected the range
/// argument, but the bundled stdlib's
/// `MutableCollection<out T>.remove(element: T)` extension was missing the
/// upstream `@OnlyInputTypes` annotation, so its type parameter was inferred
/// as `Any` and accepted any argument type.
@Suite
struct MutableCollectionRemoveRangeArgumentTests {
    @Test
    func rangeArgumentsAreRejected() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val ints = mutableListOf(1, 2, 3, 4, 5)
            val doubles = mutableListOf(1.0, 2.0, 3.0)
            val intRangeVar = 2..4
            println(ints.remove(2..4))
            println(doubles.remove(1.5..2.5))
            println(ints.remove(intRangeVar))
        }
        """, expecting: [.error(count: 3)], includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.count == 3, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func elementArgumentsStillResolve() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val ints = mutableListOf(1, 2, 3, 4, 5)
            val set = mutableSetOf(1, 2, 3)
            val rangeElements = mutableListOf(1..3, 4..6)
            println(ints.remove(2))
            println(set.remove(2))
            println(rangeElements.remove(1..3))
            println(ints.removeAll(listOf(2, 3)))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct MutableCollectionAddArgumentTests {
    @Test(arguments: ["MutableSet", "MutableList", "MutableCollection"])
    func insertionKeepsElementTypeAndNullability(collection: String) throws {
        let sources = [
            "fun bad(values: \(collection)<String>) { values.add(null) }",
            "fun bad(values: \(collection)<String>) { values.add(1) }",
            "fun good(values: \(collection)<String?>) { values.add(null) }",
            "fun <E> good(values: \(collection)<E>, value: E) { values.add(value) }",
        ]
        for (index, source) in sources.enumerated() {
            let support = collection == "MutableSet"
                ? "package kotlin.collections; interface MutableSet<E> : MutableCollection<E>"
                : ""
            let context = try semaContext(from: [support, source], expecting: index < 2 ? [.error(atLeast: true)] : [], includeStdlib: false)
            #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0025" })
            #expect(context.diagnostics.hasError == (index < 2), "\(source): \(context.diagnostics.diagnostics)")
        }
    }
}

@Suite
struct MutableMapJava8DefaultMethodsTests {
    @Test
    func unmarkedRemoveOverloadsRequireOverrideEvenWithTheCanonicalOwnerName() throws {
        _ = try semaContext(from: """
        package kotlin.collections
        interface MutableMap<K, V> {
            fun remove(key: K): V?
            fun remove(key: K, value: V): Boolean
        }
        interface Intermediate : MutableMap<String, Int> {
            fun remove(key: String, value: String): Boolean
        }
        interface Child : Intermediate {
            fun remove(key: String): Int?
            fun remove(key: String, value: Int): Boolean
        }
        """, expecting: [.error("KSWIFTK-SEMA-OVERRIDE", containing: "remove", count: 2)])
    }

    @Test
    func java8DefaultMethodsResolveFromSource() throws {
        let source = try diffCaseSource("kuu_3123_mutable_map_java8_defaults.kt", file: #filePath)
        let ctx = try semaContext(from: source, emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func java8ComputeResolvesFromSource() throws {
        let source = try diffCaseSource("kuu_4040_mutable_map_compute.kt", file: #filePath)
        let ctx = try semaContext(from: source, emit: .kirDump, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

extension MutableListDispatchContractTests {
    private func predicateContext(_ source: String) throws -> CompilationContext {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        let declarations = """
        package kotlin.collections
        public external fun <T> MutableList<T>.removeAll(predicate: (T) -> Boolean): Boolean
        public external fun <T> MutableIterable<T>.removeAll(predicate: (T) -> Boolean): Boolean
        public external fun <T> MutableList<T>.retainAll(predicate: (T) -> Boolean): Boolean
        public external fun <T> MutableIterable<T>.retainAll(predicate: (T) -> Boolean): Boolean
        """
        _ = ctx.sourceManager.addFile(path: "__bundled_kotlin/collections/PredicateFixture.kt",
            contents: Data(declarations.utf8), origin: .bundledStdlib)
        try runSema(ctx)
        return ctx
    }

    @Test func ordinaryPredicateExtensionsRespectLabelsAndCallableReferences() throws {
        let ctx = try predicateContext("""
        fun positive(v: Int): Boolean = v > 0
        fun probe(xs: MutableList<Int>, values: Collection<Int>) {
            xs.removeAll { it > 0 }; xs.retainAll { it > 0 }
            xs.removeAll(predicate = { it > 0 }); xs.retainAll(predicate = { it > 0 })
            xs.removeAll(::positive); xs.retainAll(::positive)
            xs.removeAll(values); xs.retainAll(elements = values)
        }
        """)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let bindings = sema.bindings.callBindings.values.compactMap { binding -> SemanticSymbol? in
            guard let signature = sema.symbols.functionSignature(for: binding.chosenCallee),
                  let receiver = signature.receiverType,
                  resolveClassTypeSymbol(receiver, sema: sema)?.symbol.fqName == ["kotlin", "collections", "MutableList"].map(ctx.interner.intern),
                  sema.symbols.isSourceBackedSymbol(binding.chosenCallee)
            else { return nil }
            return sema.symbols.symbol(binding.chosenCallee)
        }
        for name in ["removeAll", "retainAll"] {
            #expect(bindings.filter { $0.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", name] }.count == 3)
        }
    }

    @Test func predicateExtensionsRejectWrongLabelsAndNonLocalReturns() throws {
        let ctx = try predicateContext("""
        fun wrongRemove(xs: MutableList<Int>) = xs.removeAll(wrong = { x: Int -> x > 0 })
        fun wrongRetain(xs: MutableList<Int>) = xs.retainAll(wrong = { x: Int -> x > 0 })
        fun wrongSafeRemove(xs: MutableList<Int>?) = xs?.removeAll(wrong = { x: Int -> x > 0 })
        fun wrongSafeRetain(xs: MutableList<Int>?) = xs?.retainAll(wrong = { x: Int -> x > 0 })
        fun wrongSafeType(xs: MutableList<Int>?) = xs?.removeAll { _: String -> false }
        fun wrongSafeArity(xs: MutableList<Int>?) = xs?.retainAll { x: Int, y: Int -> x > y }
        fun wrongDirectType(xs: MutableList<Int>) = xs.removeAll { _: String -> false }
        fun wrongDirectArity(xs: MutableList<Int>) = xs.retainAll { x: Int, y: Int -> x > y }
        fun wrongNamedType(xs: MutableList<Int>?) = xs?.removeAll(predicate = { _: String -> false })
        fun wrongNamedArity(xs: MutableList<Int>?) = xs?.retainAll(predicate = { x: Int, y: Int -> x > y })
        fun escapeRemove(xs: MutableList<Int>): Int { xs.removeAll { if (it > 0) return it; false }; return -1 }
        fun escapeRetain(xs: MutableList<Int>): Int { xs.retainAll { if (it > 0) return it; true }; return -1 }
        fun escapeSafeRemove(xs: MutableList<Int>?): Int { xs?.removeAll { if (it > 0) return it; false }; return -1 }
        fun escapeSafeRetain(xs: MutableList<Int>?): Int { xs?.retainAll { if (it > 0) return it; true }; return -1 }
        """)
        #expect(ctx.errorDiagnostics.count == 14)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = ast.arena.exprs.enumerated().compactMap { index, expr -> (ExprID, SourceRange)? in
            switch expr {
            case let .memberCall(_, _, _, _, range), let .safeMemberCall(_, _, _, _, range):
                return ctx.sourceManager.origin(of: range.start.file) == .user
                    ? (ExprID(rawValue: Int32(index)), range) : nil
            default: return nil
            }
        }.sorted { $0.1.start.offset < $1.1.start.offset }
        #expect(calls.count == 14)
        let expectedCodes = Array(repeating: "KSWIFTK-SEMA-0002", count: 4)
            + (0..<3).flatMap { _ in ["KSWIFTK-SEMA-0025", "KSWIFTK-SEMA-0433"] }
            + Array(repeating: "KSWIFTK-SEMA-0042", count: 4)
        for ((id, range), code) in zip(calls, expectedCodes) {
            #expect(ctx.errorDiagnostics.filter { diagnostic in
                diagnostic.code == code && diagnostic.primaryRange.map {
                    range.contains(SourceRange(start: $0.start, end: $0.start))
                } == true
            }.count == 1)
            let binding = sema.bindings.callBinding(for: id)
            if code == "KSWIFTK-SEMA-0002" {
                #expect(binding == nil)
            } else if let binding {
                // Contextual error recovery can retain the selected source
                // target, but may not invent an arity-only substitution.
                #expect(binding.substitutedTypeArguments == [sema.types.intType])
                #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            }
        }
    }

    @Test func predicateExtensionsKeepLexicalPriorityAndSafeReceivers() throws {
        let ctx = try predicateContext("""
        package probe
        fun MutableList<Int>.removeAll(local: (Int) -> Boolean): String = "localRemove"
        fun MutableList<Int>.retainAll(local: (Int) -> Boolean): String = "localRetain"
        fun remove(xs: MutableList<Int>): String = xs.removeAll(local = { it > 0 })
        fun retain(xs: MutableList<Int>): String = xs.retainAll(local = { it > 0 })
        fun safeRemove(xs: MutableList<Int>?): String? = xs?.removeAll(local = { it > 0 })
        fun safeRetain(xs: MutableList<Int>?): String? = xs?.retainAll(local = { it > 0 })
        """)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        for name in ["removeAll", "retainAll"] {
            #expect(sema.bindings.callBindings.values.filter {
                sema.symbols.symbol($0.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["probe", name]
            }.count == 2)
        }
        let safe = try predicateContext("""
        fun remove(xs: MutableList<Int>?): Boolean? = xs?.removeAll { it > 0 }
        fun retain(xs: MutableList<Int>?): Boolean? = xs?.retainAll { it > 0 }
        fun positive(v: Int): Boolean = v > 0
        fun callbacks(xs: MutableList<Int>?, values: Collection<Int>) {
            xs?.removeAll(predicate = { it > 0 }); xs?.retainAll(predicate = { it > 0 })
            xs?.removeAll(::positive); xs?.retainAll(::positive)
            xs?.removeAll { _: Any -> true }; xs?.retainAll { _: Any -> false }
            xs?.removeAll(values); xs?.retainAll(elements = values)
        }
        """)
        #expect(safe.errorDiagnostics.isEmpty)
    }
}
