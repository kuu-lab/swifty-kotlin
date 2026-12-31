enum TailrecLoweringPlanner {
    struct ArgumentPlan {
        let snapshots: [Int]
        let writes: [Int]
    }

    // Keep these tags in sync with TailrecPlanFFI.decodeInstruction.
    private enum InstructionKind: UInt64 {
        case other = 0, boundary, nop, jump, copy, unit, unbox, checkThrown
        case returnValue, returnUnit, rethrow
    }

    static func plan(
        function: KIRFunction,
        interner: StringInterner,
        arena: KIRArena
    ) -> [Int: ArgumentPlan]? {
        let body = function.body
        let stub = SyntheticSymbolScheme.defaultStubSymbol(for: function.symbol)
        let parameterCount = function.params.count
        var labels: [Int32: UInt64] = [:]
        for (index, instruction) in body.enumerated() {
            if case let .label(label) = instruction, labels[label] == nil {
                labels[label] = UInt64(index)
            }
        }

        var input: [UInt64] = [word(function.symbol.rawValue), word(stub.rawValue),
                               UInt64(parameterCount), UInt64(body.count)]
        input.reserveCapacity(input.count + 3 * body.count)
        var calls: [UInt64] = []
        var slotLimits: [Int: Int] = [:]
        var outputCapacity = 0
        for (index, instruction) in body.enumerated() {
            if case let .call(symbol, _, arguments, result, _, thrownResult, _, _) = instruction {
                let maskWords = symbol == stub
                    ? defaultMasks(arguments.dropFirst(parameterCount), before: index, in: body, arena: arena)
                    : []
                let resultMatches = result.flatMap { arena.exprType($0) } == function.returnType
                calls.append(contentsOf: [
                    UInt64(index), word(symbol?.rawValue), UInt64(arguments.count),
                    word(result?.rawValue), word(thrownResult?.rawValue), resultMatches ? 1 : 0,
                    UInt64(maskWords.count),
                ])
                calls.append(contentsOf: maskWords)
                let slotLimit = min(arguments.count, parameterCount)
                slotLimits[index] = slotLimit
                outputCapacity += 2 + 2 * slotLimit
            }
            let (kind, first, second) = encode(
                instruction, labels: labels, returnType: function.returnType, interner: interner, arena: arena
            )
            input.append(contentsOf: [kind.rawValue, first, second])
        }
        if calls.isEmpty { return [:] }
        input.append(contentsOf: calls)
        guard let output = LeanParser.tailrecPlan(input, outputCapacity: outputCapacity) else { return nil }

        var plans: [Int: ArgumentPlan] = [:]
        var cursor = 0
        while cursor < output.count {
            guard output.count - cursor >= 2,
                  let index = Int(exactly: output[cursor]), let limit = slotLimits[index],
                  let count = Int(exactly: output[cursor + 1]), count <= limit,
                  count <= (output.count - cursor - 2) / 2, plans[index] == nil
            else { return nil }
            cursor += 2
            let snapshots = output[cursor ..< cursor + count]
            let writes = output[cursor + count ..< cursor + 2 * count]
            guard snapshots.allSatisfy({ $0 < UInt64(limit) }),
                  writes.allSatisfy({ $0 < UInt64(limit) })
            else { return nil }
            plans[index] = ArgumentPlan(snapshots: snapshots.map(Int.init), writes: writes.map(Int.init))
            cursor += 2 * count
        }
        return plans
    }

    static func pruneUnreachableJoins(_ instructions: [KIRInstruction]) -> [KIRInstruction]? {
        var input: [UInt64] = [UInt64(instructions.count)]
        input.reserveCapacity(1 + instructions.count * 2)
        for instruction in instructions {
            // These tags use the ControlFlowBlocks.instructionAt wire format.
            let flow: (kind: UInt64, target: Int32) = switch instruction {
            case let .label(label): (1, label)
            case let .jump(label): (2, label)
            case let .jumpIfEqual(_, _, label), let .jumpIfNotNull(_, label): (3, label)
            case .returnValue, .returnUnit, .rethrow, .nonLocalReturn: (4, 0)
            case .beginBlock, .endBlock: (5, 0)
            default: (0, 0)
            }
            input.append(flow.kind)
            input.append(UInt64(UInt32(bitPattern: flow.target)))
        }

        guard let result = LeanParser.runScan(TailrecJoinPruningInput(words: input)),
              result.valid == 1
        else { return nil }

        var pruned: [KIRInstruction] = []
        pruned.reserveCapacity(result.indices.count)
        var previous = -1
        for word in result.indices {
            guard word < UInt64(instructions.count), Int(word) > previous else { return nil }
            previous = Int(word)
            pruned.append(instructions[previous])
        }
        return pruned
    }

    private static func word(_ id: Int32?) -> UInt64 {
        id.map { UInt64(UInt32(bitPattern: $0)) } ?? .max
    }

    private static func encode(
        _ instruction: KIRInstruction,
        labels: [Int32: UInt64],
        returnType: TypeID,
        interner: StringInterner,
        arena: KIRArena
    ) -> (InstructionKind, UInt64, UInt64) {
        switch instruction {
        case .label, .beginBlock, .endBlock: return (.boundary, 0, 0)
        case .nop: return (.nop, 0, 0)
        case let .jump(label): return (.jump, labels[label] ?? .max, 0)
        case let .copy(source, destination): return (.copy, word(source.rawValue), word(destination.rawValue))
        case let .constValue(destination, .unit): return (.unit, word(destination.rawValue), 0)
        case let .call(nil, callee, arguments, .some(result), false, nil, _, _):
            if arguments.count == 1 {
                let name = interner.resolve(callee)
                if name.hasPrefix("__kk_unbox_"), name.hasSuffix("_static") {
                    return (.unbox, word(arguments[0].rawValue), word(result.rawValue))
                }
            }
            return (.other, 0, 0)
        case let .jumpIfNotNull(value, label): return (.checkThrown, word(value.rawValue), labels[label] ?? .max)
        case let .returnValue(value):
            return (.returnValue, word(value.rawValue), arena.exprType(value) == returnType ? 1 : 0)
        case .returnUnit: return (.returnUnit, 0, 0)
        case let .rethrow(value): return (.rethrow, word(value.rawValue), 0)
        default: return (.other, 0, 0)
        }
    }

    /// Resolve the mask operands from the KIR arena or the current straight-line block.
    /// An empty array also represents a mask that could not be resolved.
    private static func defaultMasks(
        _ masks: ArraySlice<KIRExprID>,
        before callIndex: Int,
        in body: [KIRInstruction],
        arena: KIRArena
    ) -> [UInt64] {
        var words: [UInt64] = []
        for mask in masks {
            if case let .intLiteral(value)? = arena.expr(mask) {
                words.append(UInt64(bitPattern: value))
                continue
            }
            var found: Int64?
            for instruction in body[..<callIndex].reversed() {
                switch instruction {
                case .label, .jump, .jumpIfEqual, .jumpIfNotNull: return []
                case let .constValue(destination, .intLiteral(value)) where destination == mask:
                    found = value
                default: continue
                }
                break
            }
            guard let found else { return [] }
            words.append(UInt64(bitPattern: found))
        }
        return words
    }
}
