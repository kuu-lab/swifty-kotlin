import CompilerCore

extension NativeEmitter.FunctionEmissionContext {
    func emitGCGlobalStore(
        symbol: SymbolID,
        pointer: LLVMCAPIBindings.LLVMValueRef,
        value: LLVMCAPIBindings.LLVMValueRef
    ) {
        let isThreadLocal = emitter.threadLocalGCGlobalSymbols.contains(symbol)
            || emitter.hasNativeThreadLocalAnnotation(symbol)
        let calleeName = isThreadLocal ? "kk_gc_store_thread_local_global" : "kk_gc_store_global"
        guard let callee = declareExternalFunction(
            named: calleeName, argumentCount: 2, appendThrownChannel: false
        )
        else {
            _ = bindings.buildStore(builder, value: value, pointer: pointer)
            return
        }
        _ = bindings.buildCall(
            builder, functionType: callee.type, callee: callee.value,
            arguments: [pointer, value], name: "gc_global_store"
        )
    }

    func emitGCShadowParameterRoots() {
        for (index, parameter) in function.params.enumerated() {
            guard gcRootSlotsByParameter[index] == nil,
                  isPotentialGCReference(parameter.type),
                  let value = bindings.getParam(function: llvmFunction.value, index: UInt32(index))
            else { continue }
            emitGCShadowSet(slot: index, value: value)
        }
    }

    func emitGCShadowSet(_ result: KIRExprID?, value: LLVMCAPIBindings.LLVMValueRef?) {
        guard let result, result.rawValue >= 0,
              isPotentialGCReference(module.arena.exprType(result))
        else { return }
        // Precise root frames already scan this expression's native stack slot.
        // Mirroring it into the shadow frame costs a locked runtime call for
        // every assignment without adding a root.
        guard !hasGCRootSlot(for: result) else { return }
        emitGCShadowSet(slot: function.params.count + Int(result.rawValue), value: value)
    }

    func gcShadowSlot(for result: KIRExprID) -> LLVMCAPIBindings.LLVMValueRef? {
        guard result.rawValue >= 0,
              isPotentialGCReference(module.arena.exprType(result)),
              !stringAggregateBridge.isStringAggregateType(module.arena.exprType(result))
        else { return nil }
        return bindings.constInt(int64Type, value: UInt64(function.params.count + Int(result.rawValue)))
    }

    private func emitGCShadowSet(slot: Int, value: LLVMCAPIBindings.LLVMValueRef?) {
        guard let value, !bindings.isAggregateStructValue(value),
              let index = bindings.constInt(int64Type, value: UInt64(bitPattern: Int64(slot)), signExtend: true),
              let callee = declareExternalFunction(
                  named: "__kk_gc_shadow_set", argumentCount: 2, appendThrownChannel: false
              )
        else { return }
        _ = bindings.buildCall(builder, functionType: callee.type, callee: callee.value, arguments: [index, value], name: "gc_root_set")
    }

    // Retiring only shortens a handoff's lifetime, so skipping it for a
    // non-null primitive result is conservative: the word stays rooted until
    // the next safepoint or frame pop. Retiring it would instead cost a
    // GC-locked runtime call per arithmetic step in hot loops.
    func emitGCShadowRetireReturnHandoff(_ result: KIRExprID?, value: LLVMCAPIBindings.LLVMValueRef?) {
        guard let value, !bindings.isAggregateStructValue(value) else { return }
        if let result, result.rawValue >= 0, !isPotentialGCReference(module.arena.exprType(result)) {
            return
        }
        emitGCShadowSet(slot: -1, value: value)
    }

    func prepareGCSafepoints() throws {
        guard let voidType = bindings.voidType(context: context),
              let safepointFn = declareExternalFunction(
                  named: "__kk_gc_safepoint",
                  parameterTypes: [],
                  returnType: voidType
              )
        else {
            throw LLVMBackendError.nativeEmissionFailed("failed to declare GC safepoint hooks")
        }
        gcSafepointFunction = safepointFn
    }

    func emitGCSafepoint() {
        guard let safepointFn = gcSafepointFunction else { return }
        _ = bindings.buildCall(
            builder,
            functionType: safepointFn.type,
            callee: safepointFn.value,
            arguments: [],
            name: ""
        )
    }

    func clearDeadGCRoots(_ deadExpressions: [KIRExprID]) {
        guard !deadExpressions.isEmpty, !bindings.hasTerminator(currentBlock) else { return }
        for expr in deadExpressions {
            storeGCRoot(for: expr, value: zeroValue)
            emitGCShadowSet(expr, value: zeroValue)
        }
    }

    struct FunctionLivenessAnalysis {
        let deadAfterInstruction: [[KIRExprID]]
        let deadOnFallthrough: [[KIRExprID]]
        let deadOnLabelEntry: [[KIRExprID]]
    }

    func computeFunctionLivenessAnalysis() -> FunctionLivenessAnalysis {
        let body = function.body
        let count = body.count
        let trackedByRawValue = copyTargetAllocas.keys
            .map(KIRExprID.init(rawValue:))
            .filter { hasGCRootSlot(for: $0) }
            .sorted { $0.rawValue < $1.rawValue }
        let maxTrackedRawValue = trackedByRawValue.last.map { Int($0.rawValue) } ?? -1
        let shadowSlotBase = gcRootFrameSlotCount + function.params.count
        let clearanceRootCount = shadowSlotBase + maxTrackedRawValue + 1
        let clearanceSlots = trackedByRawValue.map { expression in
            gcRootFrameSlotOrdinalByExpression[expression.rawValue]
                ?? shadowSlotBase + Int(expression.rawValue)
        }

        guard count > 0, !trackedByRawValue.isEmpty, Set(clearanceSlots).count == clearanceSlots.count else {
            let empty = [[KIRExprID]](repeating: [], count: count)
            return FunctionLivenessAnalysis(deadAfterInstruction: empty, deadOnFallthrough: empty, deadOnLabelEntry: empty)
        }

        var bitIndexByRawValue: [Int32: Int] = [:]
        bitIndexByRawValue.reserveCapacity(trackedByRawValue.count)
        for (index, exprID) in trackedByRawValue.enumerated() {
            bitIndexByRawValue[exprID.rawValue] = index
        }
        let wordCount = (trackedByRawValue.count + 63) / 64

        var useBits = Array(repeating: [Int](), count: count)
        var defBits = Array(repeating: [Int](), count: count)
        var labelBlockIndex: [Int32: Int] = [:]
        var blockStart: [Int] = []
        blockStart.reserveCapacity(count / 8 + 1)
        // Collect uses/defs and CFG leaders in the same immutable body walk.
        // Only tracked roots are materialized into the Lean liveness rows.
        for (index, instruction) in body.enumerated() {
            assignmentTargetPlan.forEachTarget(at: index) { target in
                if let bit = bitIndexByRawValue[target.rawValue] {
                    defBits[index].append(bit)
                }
            }
            forEachUseExpression(for: instruction) { expression in
                if let bit = bitIndexByRawValue[expression.rawValue] {
                    useBits[index].append(bit)
                }
            }
            var leader = index == 0
            if !leader {
                switch instruction {
                case .label:
                    leader = true
                default:
                    switch body[index - 1] {
                    case .jump, .jumpIfEqual, .jumpIfNotNull, .returnIfEqual,
                         .beginNonLocalReturnScope, .returnUnit, .returnValue,
                         .rethrow, .nonLocalReturn, .resumeNonLocalReturn:
                        leader = true
                    default:
                        break
                    }
                }
            }
            if leader {
                let block = blockStart.count
                blockStart.append(index)
                if case let .label(id) = instruction, labelBlockIndex[id] == nil {
                    labelBlockIndex[id] = block
                }
            }
        }
        let blockCount = blockStart.count
        var blockEnd = [Int](repeating: 0, count: blockCount)
        for block in 0 ..< blockCount {
            blockEnd[block] = (block + 1 < blockCount ? blockStart[block + 1] : count) - 1
        }

        // Every target label starts a block, and falling through from a
        // block's last instruction reaches the next block. No per-instruction block
        // map is needed to translate either successor.
        func blockSuccessors(at block: Int) -> [Int] {
            let next = block + 1
            switch body[blockEnd[block]] {
            case let .jump(target):
                return labelBlockIndex[target].map { [$0] } ?? []
            case let .jumpIfEqual(_, _, target),
                 let .jumpIfNotNull(_, target),
                 let .beginNonLocalReturnScope(_, target, _):
                var successors: [Int] = []
                if next < blockCount {
                    successors.append(next)
                }
                if let targetBlock = labelBlockIndex[target], !successors.contains(targetBlock) {
                    successors.append(targetBlock)
                }
                return successors
            case .returnUnit, .returnValue, .rethrow, .nonLocalReturn, .resumeNonLocalReturn:
                return []
            default:
                return next < blockCount ? [next] : []
            }
        }

        var blockSuccs = Array(repeating: [Int](), count: blockCount)
        var blockPreds = Array(repeating: [Int](), count: blockCount)
        for block in 0 ..< blockCount {
            let succBlocks = blockSuccessors(at: block)
            blockSuccs[block] = succBlocks
            for succBlock in succBlocks {
                blockPreds[succBlock].append(block)
            }
        }

        let rows = requireLeanResult(LeanGCRootLivenessPlanner.packedRows(
            rootCount: trackedByRawValue.count, blockStarts: blockStart,
            successors: blockSuccs, uses: useBits, defs: defBits
        ))
        let liveOutOffset = blockCount * wordCount

        func bitIsSet(_ bits: [UInt64], _ bit: Int) -> Bool {
            bits[bit >> 6] & (UInt64(1) << UInt64(bit & 63)) != 0
        }

        func setBitIndices(_ bits: [UInt64]) -> [Int] {
            var indices: [Int] = []
            for word in 0 ..< wordCount {
                var wordBits = bits[word]
                while wordBits != 0 {
                    let bit = wordBits.trailingZeroBitCount
                    indices.append(word * 64 + bit)
                    wordBits &= wordBits - 1
                }
            }
            return indices
        }

        // All callers construct these candidates by excluding the corresponding
        // live row before calling this helper. Preserve the mandatory Lean
        // clearance plan (including slot validation and candidate order).
        func filterDeadExpressions(_ deadBits: [Int]) -> [KIRExprID] {
            guard !deadBits.isEmpty else { return [] }
            var candidates: [Int32] = []
            var slots: [Int32: Int] = [:]
            for (index, bit) in deadBits.enumerated() {
                let candidate = Int32(index)
                candidates.append(candidate)
                slots[candidate] = clearanceSlots[bit]
            }
            let plan = requireLeanResult(LeanGCRootClearancePlanner.plan(
                candidates: candidates,
                live: [],
                slots: slots,
                rootCount: clearanceRootCount
            ))
            return plan.map { trackedByRawValue[deadBits[Int($0)]] }
        }

        var deadAfterInstruction = Array(repeating: [KIRExprID](), count: count)
        var deadOnFallthrough = Array(repeating: [KIRExprID](), count: count)
        var deadOnLabelEntry = Array(repeating: [KIRExprID](), count: count)
        var current = [UInt64](repeating: 0, count: wordCount)
        var incoming = [UInt64](repeating: 0, count: wordCount)

        for block in 0 ..< blockCount {
            let base = block * wordCount
            for word in 0 ..< wordCount {
                current[word] = rows[liveOutOffset + base + word]
            }
            var index = blockEnd[block]
            while index >= blockStart[block] {
                switch body[index] {
                case .constValue, .binary, .unary, .nullAssert, .call, .virtualCall,
                     .copy, .storeGlobal, .loadGlobal:
                    var bits: [Int] = []
                    for bit in useBits[index] where !bitIsSet(current, bit) {
                        bits.append(bit)
                    }
                    for bit in defBits[index] where !bitIsSet(current, bit) {
                        bits.append(bit)
                    }
                    if !bits.isEmpty {
                        bits.sort()
                        var dead: [Int] = []
                        dead.reserveCapacity(bits.count)
                        var previous = -1
                        for bit in bits where bit != previous {
                            dead.append(bit)
                            previous = bit
                        }
                        deadAfterInstruction[index] = filterDeadExpressions(dead)
                    }
                case .jumpIfEqual, .jumpIfNotNull, .returnIfEqual:
                    if index + 1 < count {
                        let nextBase = (block + 1) * wordCount
                        for word in 0 ..< wordCount {
                            incoming[word] = current[word] & ~rows[nextBase + word]
                        }
                        for bit in useBits[index] + defBits[index] {
                            let word = bit >> 6
                            let mask = UInt64(1) << UInt64(bit & 63)
                            if rows[nextBase + word] & mask == 0 {
                                incoming[word] |= mask
                            }
                        }
                        deadOnFallthrough[index] = filterDeadExpressions(setBitIndices(incoming))
                    }
                case .label:
                    var hasIncoming = false
                    for pred in blockPreds[block] {
                        let predBase = pred * wordCount
                        if hasIncoming {
                            for word in 0 ..< wordCount {
                                incoming[word] |= rows[liveOutOffset + predBase + word]
                            }
                        } else {
                            for word in 0 ..< wordCount {
                                incoming[word] = rows[liveOutOffset + predBase + word]
                            }
                            hasIncoming = true
                        }
                        let predEnd = blockEnd[pred]
                        for bit in useBits[predEnd] + defBits[predEnd] {
                            incoming[bit >> 6] |= UInt64(1) << UInt64(bit & 63)
                        }
                    }
                    if hasIncoming {
                        for word in 0 ..< wordCount {
                            incoming[word] &= ~rows[base + word]
                        }
                        deadOnLabelEntry[index] = filterDeadExpressions(setBitIndices(incoming))
                    }
                default:
                    break
                }
                for bit in defBits[index] {
                    current[bit >> 6] &= ~(UInt64(1) << UInt64(bit & 63))
                }
                for bit in useBits[index] {
                    current[bit >> 6] |= UInt64(1) << UInt64(bit & 63)
                }
                index -= 1
            }
        }

        return FunctionLivenessAnalysis(
            deadAfterInstruction: deadAfterInstruction,
            deadOnFallthrough: deadOnFallthrough,
            deadOnLabelEntry: deadOnLabelEntry
        )
    }

    /// Visit the same ordered application uses, including duplicate operands.
    /// Call arguments are already stored in the instruction; avoid copying
    /// scalar operands or receiver-plus-argument arrays before filtering.
    func forEachUseExpression(for instruction: KIRInstruction, _ visit: (KIRExprID) -> Void) {
        switch instruction {
        case let .binary(_, lhs, rhs, _),
             let .jumpIfEqual(lhs, rhs, _),
             let .returnIfEqual(lhs, rhs):
            visit(lhs)
            visit(rhs)
        case let .unary(_, operand, _),
             let .nullAssert(operand, _),
             let .jumpIfNotNull(operand, _),
             let .copy(from: operand, _),
             let .storeGlobal(value: operand, _),
             let .rethrow(operand),
             let .returnValue(operand),
             let .resumeNonLocalReturn(operand),
             let .beginNonLocalReturnScope(value: operand, _, _):
            visit(operand)
        case let .nonLocalReturn(value, _):
            if let value { visit(value) }
        case let .call(_, _, arguments, _, _, _, _, _):
            arguments.forEach(visit)
        case let .virtualCall(_, _, receiver, arguments, _, _, _, _):
            visit(receiver)
            arguments.forEach(visit)
        case .nop, .beginBlock, .endBlock, .label, .jump, .constValue, .loadGlobal,
             .returnUnit, .endNonLocalReturnScope, .beginFinallyGuard, .endFinallyGuard,
             .beginFinallyCleanup, .endFinallyCleanup:
            break
        }
    }

    private func isPotentialGCReference(_ type: TypeID?) -> Bool {
        guard let type, let typeSystem else { return true }
        switch typeSystem.kind(of: type) {
        case .primitive(_, .nonNull), .unit, .nullableUnit, .platformUnit, .nothing:
            return false
        default:
            return true
        }
    }
}
