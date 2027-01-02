final class BoxUnboxCancellationPass: LoweringPass {
    static let name = "BoxUnboxCancellation"
    static let requiredStage: KIRStage = .abiLowered
    static let producedStage: KIRStage = .abiLowered

    private struct Box {
        let index: Int
        let source: KIRExprID
        let unboxCallees: Set<InternedString>
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        var unboxCalleesByBoxCallee: [InternedString: Set<InternedString>] = [:]
        for (box, unboxes) in BoxingCalleeTable.unboxCalleeNamesByBoxCalleeName {
            unboxCalleesByBoxCallee[ctx.interner.intern(box)] = Set(unboxes.map { ctx.interner.intern($0) })
        }
        module.arena.transformFunctions { function in
            cancel(in: function, arena: module.arena, unboxCalleesByBoxCallee: unboxCalleesByBoxCallee)
        }
        module.recordLowering(Self.name)
    }

    private func cancel(
        in function: KIRFunction,
        arena: KIRArena,
        unboxCalleesByBoxCallee: [InternedString: Set<InternedString>]
    ) -> KIRFunction {
        var boxes: [KIRExprID: Box] = [:]
        var definitionCounts: [KIRExprID: Int] = [:]
        for (index, instruction) in function.body.enumerated() {
            InlineDefinedExprIndex.forEachDefinedExpr(of: instruction) { definitionCounts[$0, default: 0] += 1 }
            guard case let .call(_, callee, arguments, result?, false, nil, _, _) = instruction,
                  arguments.count == 1,
                  let unboxCallees = unboxCalleesByBoxCallee[callee]
            else { continue }
            boxes[result] = Box(index: index, source: arguments[0], unboxCallees: unboxCallees)
        }
        boxes = boxes.filter { definitionCounts[$0.key] == 1 }
        guard !boxes.isEmpty else { return function }

        var cancelledUnboxes: [Int: KIRExprID] = [:]
        var survivingBoxes: Set<KIRExprID> = []
        for (index, instruction) in function.body.enumerated() {
            if case let .call(_, callee, arguments, _, false, nil, _, _) = instruction,
               arguments.count == 1,
               boxes[arguments[0]]?.unboxCallees.contains(callee) == true
            {
                cancelledUnboxes[index] = arguments[0]
            } else {
                forEachUsedExpr(in: instruction) { survivingBoxes.insert($0) }
            }
        }
        guard !cancelledUnboxes.isEmpty else { return function }

        var snapshots: [KIRExprID: KIRExprID] = [:]
        var boxResultsByIndex: [Int: KIRExprID] = [:]
        for result in Set(cancelledUnboxes.values) {
            guard let box = boxes[result] else { continue }
            snapshots[result] = arena.appendTemporary(type: arena.exprType(box.source))
            boxResultsByIndex[box.index] = result
        }

        var body = KIRLoweringEmitContext()
        for (index, instruction) in function.body.enumerated() {
            body.currentSourceRange = index < function.instructionLocations.count
                ? function.instructionLocations[index]
                : nil
            if let result = boxResultsByIndex[index], let box = boxes[result], let snapshot = snapshots[result] {
                body.append(.copy(from: box.source, to: snapshot))
                if survivingBoxes.contains(result) {
                    body.append(instruction)
                }
            } else if let boxResult = cancelledUnboxes[index], let snapshot = snapshots[boxResult] {
                body.append(InlineExprAliasing.rewriteInstruction(instruction, aliases: [boxResult: snapshot]))
            } else {
                body.append(instruction)
            }
        }

        var updated = function
        updated.replaceBody(body)
        return updated
    }

    private func forEachUsedExpr(in instruction: KIRInstruction, _ body: (KIRExprID) -> Void) {
        switch instruction {
        case let .jumpIfEqual(lhs, rhs, _), let .binary(_, lhs, rhs, _), let .returnIfEqual(lhs, rhs):
            body(lhs)
            body(rhs)
        case let .unary(_, operand, _), let .nullAssert(operand, _):
            body(operand)
        case let .call(_, _, arguments, _, _, _, _, _):
            arguments.forEach(body)
        case let .virtualCall(_, _, receiver, arguments, _, _, _, _):
            body(receiver)
            arguments.forEach(body)
        case let .jumpIfNotNull(value, _), let .copy(value, _), let .storeGlobal(value, _), let .rethrow(value),
             let .returnValue(value), let .beginNonLocalReturnScope(value, _, _), let .resumeNonLocalReturn(value):
            body(value)
        case let .nonLocalReturn(value, _):
            if let value { body(value) }
        case .nop, .beginBlock, .endBlock, .label, .jump, .constValue, .loadGlobal, .returnUnit,
             .endNonLocalReturnScope, .beginFinallyCleanup, .endFinallyCleanup, .beginFinallyGuard,
             .endFinallyGuard:
            break
        }
    }
}
