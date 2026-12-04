@testable import CompilerCore
import Testing

struct JVMCollectionDelegationPlanTests {
    @Test
    func existingSignaturesAndFirstEligibleCandidateDetermineThePlan() {
        let map = JVMProgramBuilder.collectionMethods("java/util/Map")
        let list = JVMProgramBuilder.collectionMethods("java/util/List")
        let listGet = list.first { $0.name == "get" }!
        let mapGet = map.first { $0.name == "get" }!
        let getOrDefault = map.first { $0.name == "getOrDefault" }!
        let mapDefaults = map.filter { $0.name == "replace" }
        let clear = list.first { $0.name == "clear" }!
        let toArray = list.filter { $0.name == "toArray" }
        func candidate(_ method: JVMProgramBuilder.CollectionMethod, mutable: Bool) -> LeanJVMCollectionDelegation.Candidate {
            .init(target: method.method, isMutable: mutable, isMutating: method.mutating, isReadOnlyOnly: method.readOnlyOnly)
        }

        let actions = LeanJVMCollectionDelegation.actions(
            existing: [.init(name: listGet.name, parameters: listGet.parameters, result: listGet.result)],
            candidates: [
                candidate(listGet, mutable: false),
                candidate(mapGet, mutable: false),
                candidate(getOrDefault, mutable: false),
            ] + mapDefaults.map { candidate($0, mutable: true) }
                + mapDefaults.map { candidate($0, mutable: false) }
                + [candidate(clear, mutable: true), candidate(clear, mutable: false)]
                + toArray.map { candidate($0, mutable: false) }
        )
        #expect(actions == [
            nil, .forward, nil, nil, nil, .unsupported, .unsupported,
            .forward, nil, .arrayHelper, .typedArrayHelper,
        ])
    }
}
