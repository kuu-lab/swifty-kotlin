
let tailrecLoopLabelBase: Int32 = 9000

final class TailrecLoweringPass: LoweringPass {
    static let name = "TailrecLowering"
    static let requiredStage: KIRStage = .raw
    static let producedStage: KIRStage = .tailrecLowered

    func shouldRun(module: KIRModule, ctx _: KIRContext) -> Bool {
        module.ensureFeaturesScanned()
        return module.features.contains(.hasTailrecFunction)
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        try rewriteTailrecFunctions(
            module: module,
            interner: ctx.interner,
            loweringName: Self.name
        )
    }

    func rewriteTailrecFunctions(
        module: KIRModule,
        interner: StringInterner,
        loweringName: String
    ) throws {
        var nextLoopLabel = tailrecLoopLabelBase
        var planningFailed = false

        module.arena.transformFunctions { function in
            guard function.isTailrec, !planningFailed else { return function }

            let maxExistingLabel = function.body.compactMap { instruction -> Int32? in
                if case let .label(id) = instruction { return id }
                return nil
            }.max() ?? (tailrecLoopLabelBase - 1)

            let loopLabel = max(nextLoopLabel, maxExistingLabel + 1)
            nextLoopLabel = loopLabel + 1

            guard let plans = TailrecLoweringPlanner.plan(
                function: function, interner: interner, arena: module.arena
            ) else {
                planningFailed = true
                return function
            }
            guard !plans.isEmpty else { return function }

            var updated = function
            let rewrittenBody = rewriteTailCalls(
                body: function.body,
                plans: plans,
                params: function.params,
                loopLabel: loopLabel,
                arena: module.arena
            )
            updated.replaceBody(
                rewrittenBody,
                locations: Array(repeating: function.sourceRange, count: rewrittenBody.count)
            )
            return updated
        }

        guard !planningFailed else {
            throw CompilerPipelineError.invalidInput("Unable to plan tailrec lowering with the bundled Lean library.")
        }
        module.recordLowering(loweringName)
    }

    private func rewriteTailCalls(
        body: [KIRInstruction],
        plans: [Int: TailrecLoweringPlanner.ArgumentPlan],
        params: [KIRParameter],
        loopLabel: Int32,
        arena: KIRArena
    ) -> [KIRInstruction] {
        var result = KIRLoweringEmitContext()
        result.instructions.reserveCapacity(body.count + 2)
        let loopInsertIndex = loopEntryIndex(body: body, params: params)
        let canonicalParamExprs = canonicalParameterExprs(
            body: Array(body[..<loopInsertIndex]),
            params: params
        )
        result.append(contentsOf: body[..<loopInsertIndex])
        result.append(.label(loopLabel))

        var instructionIndex = loopInsertIndex
        while instructionIndex < body.count {
            let instruction = body[instructionIndex]
            guard let plan = plans[instructionIndex],
                  case let .call(_, _, arguments, _, _, _, _, _) = instruction
            else {
                result.append(instruction)
                instructionIndex += 1
                continue
            }

            let saved = plan.snapshots.map { slot in
                let argument = arguments[slot]
                let temporary = arena.appendTemporary(type: arena.exprType(argument))
                result.append(.copy(from: argument, to: temporary))
                return temporary
            }
            for (slot, temporary) in zip(plan.writes, saved) {
                let parameter = params[slot]
                let expression = canonicalParamExprs[parameter.symbol]
                    ?? arena.appendExpr(.symbolRef(parameter.symbol), type: parameter.type)
                result.append(.copy(from: temporary, to: expression))
            }
            result.append(.jump(loopLabel))

            // The rest of this straight-line block can no longer use the call result.
            instructionIndex += 1
            while instructionIndex < body.count {
                switch body[instructionIndex] {
                case .label, .beginBlock, .endBlock:
                    break
                default:
                    instructionIndex += 1
                    continue
                }
                break
            }
        }
        return pruneUnreachableJoins(result.instructions)
    }

    private func pruneUnreachableJoins(_ instructions: [KIRInstruction]) -> [KIRInstruction] {
        var current = instructions
        var changed = true
        while changed {
            changed = false
            var targets: Set<Int32> = []
            for instruction in current {
                switch instruction {
                case let .jump(target), let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                    targets.insert(target)
                default:
                    break
                }
            }
            var pruned: [KIRInstruction] = []
            pruned.reserveCapacity(current.count)
            var isUnreachable = false
            for instruction in current {
                if isUnreachable {
                    switch instruction {
                    case let .label(id) where targets.contains(id):
                        pruned.append(instruction)
                        isUnreachable = false
                    case .beginBlock, .endBlock:
                        pruned.append(instruction)
                    default:
                        changed = true
                    }
                    continue
                }

                pruned.append(instruction)
                if isTerminator(instruction) {
                    isUnreachable = true
                }
            }
            current = pruned
        }
        return current
    }

    private func isTerminator(_ instruction: KIRInstruction) -> Bool {
        switch instruction {
        case .jump, .returnValue, .returnUnit, .rethrow, .nonLocalReturn:
            true
        default:
            false
        }
    }

    private func canonicalParameterExprs(
        body: [KIRInstruction],
        params: [KIRParameter]
    ) -> [SymbolID: KIRExprID] {
        let parameterSymbols = Set(params.map(\.symbol))
        var result: [SymbolID: KIRExprID] = [:]
        for instruction in body {
            guard case let .constValue(exprID, .symbolRef(symbol)) = instruction,
                  parameterSymbols.contains(symbol),
                  result[symbol] == nil
            else {
                continue
            }
            result[symbol] = exprID
        }
        return result
    }

    private func loopEntryIndex(body: [KIRInstruction], params: [KIRParameter]) -> Int {
        let parameterSymbols = Set(params.map(\.symbol))
        var index = 0
        if index < body.count, case .beginBlock = body[index] {
            index += 1
        }
        while index < body.count {
            guard case let .constValue(_, .symbolRef(symbol)) = body[index],
                  parameterSymbols.contains(symbol)
            else {
                break
            }
            index += 1
        }
        return index
    }
}

final class TailrecAfterInlineLoweringPass: LoweringPass {
    static let name = "TailrecAfterInline"
    static let requiredStage: KIRStage = .propertyLowered
    static let producedStage: KIRStage = .propertyLowered

    func shouldRun(module: KIRModule, ctx _: KIRContext) -> Bool {
        module.ensureFeaturesScanned()
        return module.features.contains(.hasTailrecFunction)
    }

    func run(module: KIRModule, ctx: KIRContext) throws {
        try TailrecLoweringPass().rewriteTailrecFunctions(
            module: module,
            interner: ctx.interner,
            loweringName: Self.name
        )
    }
}
