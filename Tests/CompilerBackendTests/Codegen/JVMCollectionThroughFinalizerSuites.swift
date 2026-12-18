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

@Suite("JVM property delegate call routing")
struct JVMDelegateCallRoutingPlannerTests {
    @Test("interface and map routes take priority over ordinary calls")
    func specialRoutesTakePriority() {
        let ordinary = LeanJVMDelegateCallRoutingPlanner.Input(
            propertyInterface: 0,
            operation: 1,
            mapAccessorsFacade: false,
            argumentCount: 2,
            foreignAvailable: true,
            foreignExtension: false,
            foreignParameterCount: 2,
            foreignResultIsUnit: false,
            referenceAvailable: true,
            referenceParameterCount: 3,
            referenceResultIsUnit: false
        )
        let interface = LeanJVMDelegateCallRoutingPlanner.authoritativePlan(
            .init(propertyInterface: 1, operation: 1, mapAccessorsFacade: true, argumentCount: 2,
                  foreignAvailable: true, foreignExtension: false, foreignParameterCount: 2,
                  foreignResultIsUnit: true, referenceAvailable: true, referenceParameterCount: 3,
                  referenceResultIsUnit: true)
        )
        let map = LeanJVMDelegateCallRoutingPlanner.authoritativePlan(
            .init(propertyInterface: 0, operation: 1, mapAccessorsFacade: true, argumentCount: 2,
                  foreignAvailable: true, foreignExtension: false, foreignParameterCount: 2,
                  foreignResultIsUnit: true, referenceAvailable: true, referenceParameterCount: 3,
                  referenceResultIsUnit: true)
        )

        #expect(LeanJVMDelegateCallRoutingPlanner.authoritativePlan(ordinary).route == .foreignMethod)
        #expect(interface.route == .interfaceGet)
        #expect(interface.abiArgumentCount == 2)
        #expect(interface.result == .value)
        #expect(map.route == .mapGet)
        #expect(map.result == .value)
    }
}

struct JVMFinalizerPlanTests {
    @Test func exitedFinalizersMatchSwiftStackWalk() {
        let cutoffs: [Int?] = [nil, 0, 1, 2, 3, 4, Int.max]
        for loopDepths in [[], [0], [0, 1, 1, 2], [2, 0, 2], [0, 0, 1]] {
            for leavingLoop in cutoffs {
                for leavingInline in cutoffs {
                    var expected: [Int] = []
                    for index in loopDepths.indices.reversed() {
                        guard leavingLoop.map({ loopDepths[index] >= $0 }) ?? true,
                              leavingInline.map({ index + 1 > $0 }) ?? true
                        else { break }
                        expected.append(index)
                    }
                    let actual = LeanParser.jvmExitedFinalizerIndices(
                        loopDepths: loopDepths, leavingLoop: leavingLoop, leavingInline: leavingInline
                    )
                    #expect(actual == expected, "\(loopDepths), loop \(String(describing: leavingLoop)), inline \(String(describing: leavingInline))")
                }
            }
        }
    }

    @Test func liveRegionsMatchSwiftSuffixFilter() {
        for count in 0...6 {
            for mask in 0..<(1 << count) {
                let activeStarts = (0..<count).map { mask & (1 << $0) != 0 }
                for regionDepth in 0...count {
                    let expected = (regionDepth..<count).filter { activeStarts[$0] }
                    let actual = LeanParser.jvmLiveFinalizerRegions(regionDepth: regionDepth, activeStarts: activeStarts)
                    #expect(actual == expected, "\(activeStarts), depth \(regionDepth)")
                }
            }
        }
    }
}
