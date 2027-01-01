@testable import CompilerCore
@testable import CompilerTestSupport
import RuntimeABI
import Testing

@Suite
struct RuntimeCollectionInterfaceSlotsTests {
    @Test
    func runtimeBridgeSlotsMatchBundledCompilerLayout() throws {
        typealias Slots = RuntimeCollectionInterfaceSlots
        let ctx = try semaContext(from: "fun probe() = Unit", includeStdlib: true)
        #expect(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let methods: [(String, String, Int, Int)] = [
            ("Collection", "isEmpty", 0, Slots.Collection.isEmpty),
            ("Collection", "contains", 1, Slots.Collection.contains),
            ("List", "get", 1, Slots.List.get),
            ("List", "listIterator", 0, Slots.List.listIterator),
            ("List", "listIterator", 1, Slots.List.listIteratorAt),
            ("List", "subList", 2, Slots.List.subList),
            ("List", "indexOf", 1, Slots.List.indexOf),
            ("List", "lastIndexOf", 1, Slots.List.lastIndexOf),
            ("MutableList", "subList", 2, Slots.MutableList.subList),
            ("MutableList", "set", 2, Slots.MutableList.set),
            ("MutableCollection", "add", 1, Slots.MutableCollection.add),
            ("MutableSet", "add", 1, Slots.MutableSet.add),
            ("Map", "isEmpty", 0, Slots.Map.isEmpty),
            ("Map", "get", 1, Slots.Map.get),
            ("Map", "containsKey", 1, Slots.Map.containsKey),
            ("Map", "containsValue", 1, Slots.Map.containsValue),
            ("MutableMap", "put", 2, Slots.MutableMap.put),
            ("MutableMap", "putAll", 1, Slots.MutableMap.putAll),
            ("MutableMap", "remove", 1, Slots.MutableMap.remove),
            ("MutableMap", "clear", 0, Slots.MutableMap.clear),
        ]
        for (ownerName, name, arity, slot) in methods {
            let fqName = (["kotlin", "collections"] + ownerName.split(separator: ".").map(String.init)).map(ctx.interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
            let layout = try #require(sema.symbols.nominalLayout(for: owner))
            let member = try #require(sema.symbols.lookupAll(fqName: fqName + [ctx.interner.intern(name)]).first {
                sema.symbols.parentSymbol(for: $0) == owner
                    && sema.symbols.symbol($0)?.flags.contains(.extensionMemberAlias) == false
                    && sema.symbols.functionSignature(for: $0)?.parameterTypes.count == arity
            })
            #expect(layout.vtableSlots[member] == slot, "\(ownerName).\(name)/\(arity)")
        }
        let getters: [(String, String, Int)] = [
            ("Collection", "size", Slots.Collection.size),
            ("Set", "size", Slots.Set.size),
            ("Map", "entries", Slots.Map.entries),
            ("Map", "keys", Slots.Map.keys),
            ("Map", "size", Slots.Map.size),
            ("Map", "values", Slots.Map.values),
            ("Map.Entry", "key", Slots.MapEntry.key),
            ("Map.Entry", "value", Slots.MapEntry.value),
        ]
        for (ownerName, name, slot) in getters {
            let fqName = (["kotlin", "collections"] + ownerName.split(separator: ".").map(String.init)).map(ctx.interner.intern)
            let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
            let actual = kirInterfacePropertyGetterSlots(interfaceSymbol: owner, sema: sema, interner: ctx.interner)
            let getter = try #require(actual.first { $0.propertyName == ctx.interner.intern(name) })
            #expect(getter.slot == slot, "\(ownerName).\(name)")
        }
    }
}
