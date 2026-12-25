@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FlowArgumentClosureLoweringTests {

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

    @Test
    func loweringDoesNotSeedAnUnrelatedProducerWithoutFlowArguments() throws {
        let (rewritten, interner) = try lowerContainerSeededGraph(
            writeCallee: "kk_array_set", seedCallee: "ordinaryCall"
        )
        #expect(!containsFlowEmitBridge(rewritten, interner: interner))
    }

    private func containsFlowEmitBridge(_ function: KIRFunction, interner: StringInterner) -> Bool {
        let bridge = interner.intern("kk_flow_emit")
        return function.body.contains { instruction in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return false }
            return callee == bridge
        }
    }

    private func lowerContainerSeededGraph(writeCallee: String, seedCallee: String = "flow") throws -> (KIRFunction, StringInterner) {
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
            .call(callee: interner.intern(seedCallee), arguments: [containerAlias],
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
