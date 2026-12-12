#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct CollectionCallPropagationTests {
    private typealias State = CollectionLiteralLoweringSupport.CollectionRewriteState

    private struct Fixture {
        let interner = StringInterner()
        let arena = KIRArena()

        func temporary() -> KIRExprID {
            arena.appendTemporary(type: nil)
        }

        func call(_ name: String, _ arguments: [KIRExprID] = [], result: KIRExprID?) -> KIRInstruction {
            .call(callee: interner.intern(name), arguments: arguments, result: result, canThrow: false)
        }

        func scan(_ body: [KIRInstruction]) -> State {
            let function = KIRFunction(
                symbol: SymbolID(rawValue: 1000), name: interner.intern("probe"), params: [],
                returnType: TypeSystem().unitType, body: body + [.returnUnit],
                isSuspend: false, isInline: false
            )
            var state = State()
            CollectionLiteralLoweringSupport().collectInitialCollectionExprIDs(
                function: function, lookup: CollectionLiteralLookupTables(interner: interner),
                arena: arena, sema: nil, interner: interner, state: &state
            )
            return state
        }
    }

    @Test(arguments: 0 ..< 8)
    func directOperationResultFacts(receiverFacts: Int) {
        let fixture = Fixture()
        let receiver = fixture.temporary()
        let receiverIsList = receiverFacts & 1 != 0
        let receiverIsMap = receiverFacts & 2 != 0
        let receiverIsRange = receiverFacts & 4 != 0
        let listToMap: Set<String> = [
            "groupBy", "associateBy", "associateWith", "associate", "associateByTo",
            "associateWithTo", "groupByTo",
        ]
        let mapToList: Set<String> = ["map", "toList"]
        let mapToMap: Set<String> = ["filter", "mapValues", "mapKeys", "filterKeys", "filterValues"]
        let listToList: Set<String> = [
            "take", "drop", "reversed", "asReversed", "sorted", "distinct", "shuffled", "scan", "runningFold",
        ]
        let rangeToList: Set<String> = [
            "toList", "map", "mapIndexed", "mapNotNull", "filter", "filterIndexed", "filterNot",
            "chunked", "windowed", "take", "drop", "sorted",
        ]
        let allNames = listToMap.union(mapToList).union(mapToMap).union(listToList).union(rangeToList)
            .union(["userOperation", "associateTo", "toSet"])
        let results = allNames.sorted().map { (name: $0, id: fixture.temporary()) }

        var calls: [KIRInstruction] = []
        if receiverIsList { calls.append(fixture.call("listOf", result: receiver)) }
        if receiverIsMap { calls.append(fixture.call("mapOf", result: receiver)) }
        if receiverIsRange { calls.append(fixture.call("__kk_op_rangeTo", result: receiver)) }
        calls += results.map { fixture.call($0.name, [receiver], result: $0.id) }
        let state = fixture.scan(calls)

        for (name, id) in results {
            let expectedList = (receiverIsMap && mapToList.contains(name))
                || (receiverIsList && listToList.contains(name))
                || (receiverIsRange && rangeToList.contains(name))
            let expectedMap = (receiverIsList && listToMap.contains(name))
                || (receiverIsMap && mapToMap.contains(name))
            #expect(state.listExprIDs.contains(id.rawValue) == expectedList, "List fact for \(name)")
            #expect(state.mapExprIDs.contains(id.rawValue) == expectedMap, "Map fact for \(name)")
        }
    }

    @Test
    func directCallsPropagateThroughCopiesAndUseOnlyTheFirstArgument() {
        let fixture = Fixture()
        let list = fixture.temporary()
        let grouped = fixture.temporary()
        let copied = fixture.temporary()
        let mapped = fixture.temporary()
        let taken = fixture.temporary()
        let unknown = fixture.temporary()
        let missingReceiver = fixture.temporary()
        let laterReceiver = fixture.temporary()
        let state = fixture.scan([
            fixture.call("listOf", result: list),
            fixture.call("groupBy", [list], result: grouped),
            .copy(from: grouped, to: copied),
            fixture.call("mapOf", result: mapped),
            fixture.call("map", [copied], result: mapped),
            fixture.call("take", [mapped], result: taken),
            fixture.call("groupBy", result: missingReceiver),
            fixture.call("groupBy", [unknown, list], result: laterReceiver),
            fixture.call("groupBy", [list], result: nil),
        ])

        #expect(state.mapExprIDs == Set([grouped.rawValue, copied.rawValue, mapped.rawValue]))
        #expect(state.listExprIDs == Set([list.rawValue, mapped.rawValue, taken.rawValue]))
    }
}
#endif
