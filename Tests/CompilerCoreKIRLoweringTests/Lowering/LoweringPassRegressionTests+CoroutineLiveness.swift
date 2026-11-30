#if canImport(Testing)
@testable import CompilerCore
import Testing

extension LoweringPassRegressionTests {
    @Test
    func testCoroutineLivenessMatchesSwiftReferenceAcrossBranchLoopAndCapturedSuspend() throws {
        let pass = CoroutineLoweringPass()
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let captured = arena.appendTemporary(type: types.intType)
        let condition = arena.appendTemporary(type: types.booleanType)
        let closure = arena.appendTemporary(type: types.anyType)
        let expressions = [captured, condition, closure] + (0..<62).map { _ in
            arena.appendTemporary(type: types.intType)
        }
        let expression63 = expressions[63]
        let expression64 = expressions[64]
        let callableSymbol = SymbolID(rawValue: 4814)
        arena.callableValueInfoByExprID[closure] = KIRCallableValueInfo(
            symbol: callableSymbol,
            callee: interner.intern("capturedSuspendBlock"),
            captureArguments: [captured],
            hasClosureParam: false
        )
        let instructions: [KIRInstruction] = [
            .constValue(result: captured, value: .intLiteral(42)),
            .constValue(result: condition, value: .boolLiteral(true)),
            .constValue(result: closure, value: .null),
            .jumpIfEqual(lhs: condition, rhs: condition, target: 20),
            .label(10),
            .call(callee: interner.intern("suspendPoint"), arguments: [], result: nil, canThrow: false),
            .call(callee: interner.intern("consume63"), arguments: [expression63], result: nil, canThrow: false),
            .call(callee: interner.intern("launch"), arguments: [closure], result: nil, canThrow: false),
            .jump(10),
            .label(20),
            .call(callee: interner.intern("consume64"), arguments: [expression64], result: nil, canThrow: false),
            .returnUnit,
        ]

        let lean = pass.computeLiveSetsByInstruction(instructions, arena: arena)
        let reference = swiftReferenceLiveness(instructions, arena: arena, pass: pass)

        #expect(lean.liveIn == reference.liveIn)
        #expect(lean.liveOut == reference.liveOut)
        #expect(expression63.rawValue == 63)
        #expect(expression64.rawValue == 64)
        #expect(lean.liveOut[3]?.contains(expression63) == true)
        #expect(lean.liveOut[3]?.contains(expression64) == true)
        #expect(lean.liveOut[5]?.contains(expression63) == true)
        #expect(lean.liveOut[5]?.contains(expression64) == false)
        #expect(lean.liveIn[10]?.contains(expression63) == false)
        #expect(lean.liveIn[10]?.contains(expression64) == true)
        #expect(lean.liveOut[5]?.contains(captured) == true)

        let spillPlan = pass.buildSpillPlan(
            transitionSourceIndexes: [5],
            liveOutByInstruction: lean.liveOut,
            transitionsByResumeLabel: [:]
        )
        #expect(spillPlan.exprsByTransitionSource[5]?.contains(captured) == true)

    }

    private func swiftReferenceLiveness(
        _ instructions: [KIRInstruction],
        arena: KIRArena,
        pass: CoroutineLoweringPass
    ) -> (liveIn: [Int: Set<KIRExprID>], liveOut: [Int: Set<KIRExprID>]) {
        var labelToInstructionIndex: [Int32: Int] = [:]
        for (index, instruction) in instructions.enumerated() {
            if case let .label(labelID) = instruction {
                labelToInstructionIndex[labelID] = index
            }
        }

        var successors = Array(repeating: [Int](), count: instructions.count)
        var uses = Array(repeating: Set<KIRExprID>(), count: instructions.count)
        var defs = Array(repeating: Set<KIRExprID>(), count: instructions.count)
        for (index, instruction) in instructions.enumerated() {
            successors[index] = pass.instructionSuccessors(
                at: index,
                instruction: instruction,
                totalInstructions: instructions.count,
                labelToInstructionIndex: labelToInstructionIndex
            )
            uses[index] = pass.usedExprIDs(in: instruction)
            switch instruction {
            case let .call(_, _, arguments, _, _, _, _, _):
                for argument in arguments {
                    uses[index].formUnion(arena.callableValueInfo(for: argument)?.captureArguments ?? [])
                }
            case let .virtualCall(_, _, receiver, arguments, _, _, _, _):
                for argument in [receiver] + arguments {
                    uses[index].formUnion(arena.callableValueInfo(for: argument)?.captureArguments ?? [])
                }
            default:
                break
            }
            defs[index] = pass.definedExprIDs(in: instruction)
        }

        var liveIn = Array(repeating: Set<KIRExprID>(), count: instructions.count)
        var liveOut = liveIn
        var changed = true
        while changed {
            changed = false
            for index in instructions.indices.reversed() {
                let newLiveOut = successors[index].reduce(into: Set<KIRExprID>()) { result, successor in
                    result.formUnion(liveIn[successor])
                }
                let newLiveIn = uses[index].union(newLiveOut.subtracting(defs[index]))
                if newLiveIn != liveIn[index] || newLiveOut != liveOut[index] {
                    liveIn[index] = newLiveIn
                    liveOut[index] = newLiveOut
                    changed = true
                }
            }
        }
        return (
            Dictionary(uniqueKeysWithValues: liveIn.enumerated().map { ($0.offset, $0.element) }),
            Dictionary(uniqueKeysWithValues: liveOut.enumerated().map { ($0.offset, $0.element) })
        )
    }
}
#endif
