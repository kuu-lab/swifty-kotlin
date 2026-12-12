@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowArgumentClosureLoweringTests {
    @Test
    func leanPlannerTracesBackwardEdgesAcrossCyclesAndDropsUnreachableNodes() throws {
        let nodes = try #require(LeanFlowArgumentClosurePlanner.reachableNodes(
            nodeCount: 7,
            seeds: [5],
            producerInputs: [
                [],
                [2],
                [1],
                [0],
                [3],
                [],
                [0],
            ],
            containerWrites: [
                [],
                [],
                [],
                [1],
                [],
                [4],
                [],
            ]
        ))

        #expect(nodes == [0, 1, 2, 3, 4, 5])
    }

    @Test
    func leanPlannerMatchesReferenceBackwardClosureOnRepresentativeGraphs() throws {
        let shapes: [(seeds: [Int], producerInputs: [[Int]], containerWrites: [[Int]])] = [
            (
                [0, 3],
                [[], [0], [], [2], []],
                [[], [], [], [], [3]]
            ),
            (
                [4, 4],
                [[], [0], [1], [], [2, 3]],
                [[], [], [2], [1], [3]]
            ),
            (
                [2],
                [[], [], [1], [2], [4]],
                [[], [0], [], [4], []]
            ),
        ]

        for shape in shapes {
            let expected = referenceBackwardClosure(
                seeds: shape.seeds,
                producerInputs: shape.producerInputs,
                containerWrites: shape.containerWrites
            )
            let actual = try #require(LeanFlowArgumentClosurePlanner.reachableNodes(
                nodeCount: shape.producerInputs.count,
                seeds: shape.seeds,
                producerInputs: shape.producerInputs,
                containerWrites: shape.containerWrites
            ))
            #expect(actual == expected)
        }
    }

    @Test
    func leanPlannerRejectsMalformedDenseGraphs() {
        #expect(LeanFlowArgumentClosurePlanner.reachableNodes(
            nodeCount: 2,
            seeds: [2],
            producerInputs: [[], []],
            containerWrites: [[], []]
        ) == nil)
        #expect(LeanFlowArgumentClosurePlanner.reachableNodes(
            nodeCount: 2,
            seeds: [0],
            producerInputs: [[1]],
            containerWrites: [[], []]
        ) == nil)
        #expect(LeanFlowArgumentClosurePlanner.reachableNodes(
            nodeCount: 2,
            seeds: [0],
            producerInputs: [[2], []],
            containerWrites: [[], []]
        ) == nil)
    }

    @Test(arguments: ["kk_array_set", "kk_coroutine_launcher_arg_set"])
    func loweringSeedsCallbackSymbolsThroughProducersAndContainerWrites(containerWriteCallee: String) throws {
        let (rewritten, interner) = try lowerContainerSeededGraph(writeCallee: containerWriteCallee)
        #expect(containsFlowEmitBridge(rewritten, interner: interner))
    }

    @Test
    func loweringDoesNotSeedThroughOrdinaryThreeArgumentWrites() throws {
        let (rewritten, interner) = try lowerContainerSeededGraph(writeCallee: "writeOpaque")
        #expect(!containsFlowEmitBridge(rewritten, interner: interner))
    }

    private func referenceBackwardClosure(
        seeds: [Int],
        producerInputs: [[Int]],
        containerWrites: [[Int]]
    ) -> [Int] {
        var seen: Set<Int> = []
        var pending = seeds
        while let node = pending.popLast() {
            guard seen.insert(node).inserted else { continue }
            pending.append(contentsOf: producerInputs[node])
            pending.append(contentsOf: containerWrites[node])
        }
        return seen.sorted()
    }

    private func containsFlowEmitBridge(_ function: KIRFunction, interner: StringInterner) -> Bool {
        let bridge = interner.intern("kk_flow_emit")
        return function.body.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == bridge
        }
    }

    private func lowerContainerSeededGraph(writeCallee: String) throws -> (KIRFunction, StringInterner) {
        let interner = StringInterner()
        let arena = KIRArena()
        let callbackSymbol = SymbolID(rawValue: 20)
        let callbackName = interner.intern("seededCallback")
        let callbackSymbolExpr = arena.appendTemporary()
        let producedCallback = arena.appendTemporary()
        let callbackAlias = arena.appendTemporary()
        let container = arena.appendTemporary()
        let containerAlias = arena.appendTemporary()
        let flowHandle = arena.appendTemporary()
        let zero = arena.appendExpr(.intLiteral(0))
        let emitted = arena.appendExpr(.intLiteral(7))

        let ownerBody: [KIRInstruction] = [
            .constValue(result: callbackSymbolExpr, value: .symbolRef(callbackSymbol)),
            .call(callee: interner.intern("produceCallback"), arguments: [callbackSymbolExpr],
                  result: producedCallback, canThrow: false),
            .copy(from: producedCallback, to: callbackAlias),
            .call(callee: interner.intern(writeCallee), arguments: [container, zero, callbackAlias],
                  result: nil, canThrow: false),
            .copy(from: container, to: containerAlias),
            .call(callee: interner.intern("flow"), arguments: [containerAlias],
                  result: flowHandle, canThrow: false),
            .returnUnit,
        ]
        let callbackBody: [KIRInstruction] = [
            .call(callee: interner.intern("emit"), arguments: [emitted], result: nil, canThrow: false),
            .returnUnit,
        ]
        let ownerID = arena.appendDecl(.function(KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("owner"), params: [],
            returnType: TypeSystem().unitType, body: ownerBody, isSuspend: true, isInline: false
        )))
        let callbackID = arena.appendDecl(.function(KIRFunction(
            symbol: callbackSymbol, name: callbackName, params: [],
            returnType: TypeSystem().unitType, body: callbackBody, isSuspend: true, isInline: false
        )))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [ownerID, callbackID])],
            arena: arena
        )

        CoroutineLoweringPass().lowerFlowExpressions(module: module, ctx: makeKIRContext(interner: interner))
        guard case let .function(function)? = arena.decl(callbackID) else {
            Issue.record("Expected the callback function declaration")
            throw FlowArgumentClosureTestError.missingCallback
        }
        return (function, interner)
    }

    private enum FlowArgumentClosureTestError: Error {
        case missingCallback
    }
}
