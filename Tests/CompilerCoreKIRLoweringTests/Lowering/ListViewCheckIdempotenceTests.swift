@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListViewCheckIdempotenceTests {
    @Test
    func abiLoweringReusesAnAlreadyExpandedDirectExceptionEdge() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let receiver = arena.appendExpr(.temporary(0), type: types.nullableAnyType)
        let thrown = arena.appendExpr(.temporary(1), type: types.nullableAnyType)
        let iterator = arena.appendExpr(.temporary(2), type: types.nullableAnyType)
        let check = interner.intern(try loweringRuntimeABI("list_check_modification").name)
        let iteratorCallee = interner.intern(try loweringRuntimeABI("iterable_iterator").name)
        let existing = KIRInstruction.call(
            callee: check, arguments: [receiver], result: nil,
            canThrow: true, thrownResult: thrown
        )
        let edge = KIRInstruction.jumpIfNotNull(value: thrown, target: 1)
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 7900), name: interner.intern("main"), params: [],
            returnType: types.unitType,
            body: [
                existing, edge,
                .call(callee: iteratorCallee, arguments: [receiver], result: iterator,
                      canThrow: true, thrownResult: thrown),
                edge, .returnUnit, .label(1), .rethrow(value: thrown),
            ],
            isSuspend: false, isInline: false
        )
        let id = arena.appendDecl(.function(caller))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [id])], arena: arena)
        let context = try runLowering(module: module, interner: interner, moduleName: "ImportedCheckedIterator")
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        let lowered = try findKIRFunction(named: "main", in: module, interner: interner)
        let checks = lowered.body.indices.filter { lowered.body[$0] == existing }
        try #require(checks.count == 1)
        #expect(lowered.body[checks[0] + 1] == edge)
        #expect(lowered.body.contains {
            if case let .call(_, callee, args, _, _, thrownResult, _, _) = $0 {
                return callee == iteratorCallee && args == [receiver] && thrownResult == thrown
            }
            return false
        })
    }

    @Test
    func onlyIdenticalAdjacentChecksWithAnUnmodifiedReceiverAreReused() {
        let interner = StringInterner()
        let callee = interner.intern("__kk_list_check_modification")
        let receiver = KIRExprID(rawValue: 0)
        let otherReceiver = KIRExprID(rawValue: 1)
        let thrown = KIRExprID(rawValue: 2)
        let otherThrown = KIRExprID(rawValue: 3)
        let edge = KIRInstruction.jumpIfNotNull(value: thrown, target: 7)
        let otherEdge = KIRInstruction.jumpIfNotNull(value: thrown, target: 8)
        let otherThrownEdge = KIRInstruction.jumpIfNotNull(value: otherThrown, target: 7)
        let aliasEdge = KIRInstruction.jumpIfNotNull(value: receiver, target: 7)

        func check(_ arg: KIRExprID, _ slot: KIRExprID?) -> KIRInstruction {
            .call(callee: callee, arguments: [arg], result: nil, canThrow: true, thrownResult: slot)
        }
        func append(
            _ body: [KIRInstruction], receiver: KIRExprID = receiver,
            thrownResult: KIRExprID? = thrown, continuation: [KIRInstruction] = [edge]
        ) -> [KIRInstruction] {
            var output = KIRLoweringEmitContext(body)
            ABILoweringPass().appendListViewChecks(
                arguments: [receiver], checkedIndices: [0], thrownResult: thrownResult,
                followingInstructions: continuation[...], checkCallee: callee, newBody: &output
            )
            return output.instructions
        }
        let existing = [check(receiver, thrown), edge]
        #expect(append(existing) == existing)

        let other = [check(otherReceiver, thrown), edge]
        #expect(append(other) == other + existing)
        let differentSlot = [check(receiver, otherThrown), otherThrownEdge]
        #expect(append(differentSlot) == differentSlot + existing)
        let differentTarget = [check(receiver, thrown), otherEdge]
        #expect(append(differentTarget) == differentTarget + existing)

        let intervening: [KIRInstruction] = [
            .label(9),
            .copy(from: otherReceiver, to: receiver),
            .call(callee: interner.intern("__kk_mutable_list_add"), arguments: [receiver, otherReceiver],
                  result: nil, canThrow: true, thrownResult: thrown),
        ]
        for barrier in intervening {
            let prefix = existing + [barrier]
            #expect(append(prefix) == prefix + existing)
        }

        // A check may write the receiver if the exception slot aliases it.
        let aliased = [check(receiver, receiver), aliasEdge]
        #expect(append(aliased, thrownResult: receiver, continuation: [aliasEdge]) == aliased + aliased)
        // A longer selected prefix can mutate the receiver, so even an
        // identical pair cannot be assumed to validate the same value.
        let copyingEdge = [KIRInstruction.copy(from: otherReceiver, to: receiver), edge]
        let copied = [check(receiver, thrown)] + copyingEdge
        #expect(append(copied, continuation: copyingEdge) == copied + copied)
        // No explicit exception edge: keep this existing compatibility path.
        let noEdge = [check(receiver, nil)]
        #expect(append(noEdge, thrownResult: nil, continuation: []) == noEdge + noEdge)
    }
}
