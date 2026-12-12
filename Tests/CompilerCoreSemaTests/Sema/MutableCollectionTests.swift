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
        let membersToCheck: [(String, SemaRuntimeFunction)] = [
            ("entries", .mapEntries), ("keys", .mapKeys), ("values", .mapValues),
            ("put", .mutableMapPut), ("putAll", .mutableMapPutAll), ("remove", .mutableMapRemove), ("clear", .mutableMapClear),
        ]
        for (name, bridge) in membersToCheck {
            let members = sema.symbols.lookupAll(fqName: ownerName + [ctx.interner.intern(name)]).filter {
                sema.symbols.parentSymbol(for: $0) == owner
            }
            #expect(members.count == 1, "Duplicate MutableMap.\(name)")
            let member = try #require(members.first)
            #expect(sema.symbols.isSourceBackedSymbol(member))
            let link = runtimeABIName(bridge)
            #expect(sema.symbols.externalLinkName(for: member) == link)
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
                  ["put", "putAll", "remove", "clear"].contains(ctx.interner.resolve(name)),
                  let binding = sema.bindings.callBinding(for: id)
            else { continue }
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
        let ctx = try semaContext(from: "fun probe(list: MutableList<Int>) = list.listIterator()", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "collections", "MutableList"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookup(fqName: fqName))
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
    func iterableAndSequenceAddAllBindToSourceExtensions() throws {
        let ctx = try semaContext(from: """
        fun probe(set: MutableSet<Int>, iterable: Iterable<Int>, sequence: Sequence<Int>) {
            set.addAll(iterable)
            set.addAll(sequence)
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
        #expect(checked == 2)
    }

    @Test
    func addAllExtensionsRejectWrongElementTypesAndProjections() throws {
        let ctx = try semaContext(from: """
        fun wrongIterable(set: MutableSet<Int>, input: Iterable<String>) { set.addAll(input) }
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
        #expect(checked == 9)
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
        let members: [(name: String, bridge: SemaRuntimeFunction)] = [
            ("add", .mutableCollectionAddThrowing),
            ("addAll", .mutableCollectionAddAllThrowing),
            ("clear", .mutableCollectionClearThrowing),
            ("remove", .mutableCollectionRemoveThrowing),
            ("removeAll", .mutableCollectionRemoveAllThrowing),
            ("retainAll", .mutableCollectionRetainAllThrowing),
        ]
        for (slot, memberContract) in members.enumerated() {
            let (name, bridge) = memberContract
            let member = try #require(sema.symbols.lookup(fqName: ownerFQName + [ctx.interner.intern(name)]))
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(sema.symbols.symbol(member)?.flags.contains(.synthetic) == false)
            #expect(layout.vtableSlots[member] == slot)
            #expect(sema.symbols.externalLinkName(for: member) == runtimeABIName(bridge))
        }
        let ast = try #require(ctx.ast)
        var bound = Set<String>()
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, _) = expr,
                  members.contains(where: { $0.name == ctx.interner.resolve(name) }),
                  let binding = sema.bindings.callBinding(for: ExprID(rawValue: Int32(index))),
                  let symbol = sema.symbols.symbol(binding.chosenCallee),
                  symbol.fqName.dropLast().elementsEqual(ownerFQName)
            else { continue }
            bound.insert(ctx.interner.resolve(name))
        }
        #expect(bound == Set(members.map(\.name)))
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

        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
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
