
extension CoroutineLoweringPass {
    func analyzeSuspendLoweringPlan(
        originalBody: [KIRInstruction],
        module: KIRModule,
        suspendFunctionSymbols: Set<SymbolID>,
        suspendFunctionNames: Set<InternedString>,
        runtimeSuspendCallNames: Set<InternedString>
    ) -> SuspendLoweringPlan {
        let stateBlocks = buildSuspendStateBlocks(
            originalBody: originalBody,
            suspendFunctionSymbols: suspendFunctionSymbols,
            suspendFunctionNames: suspendFunctionNames,
            runtimeSuspendCallNames: runtimeSuspendCallNames
        )
        let liveOutByInstruction = computeLiveOutByInstruction(
            originalBody,
            arena: module.arena
        )

        var transitionsByResumeLabel: [Int64: SuspendTransition] = [:]
        var transitionSourceIndexes: Set<Int> = []
        for (index, block) in stateBlocks.enumerated() {
            guard stateBlocks.indices.contains(index + 1) else {
                continue
            }
            let nextResumeLabel = stateBlocks[index + 1].resumeLabel
            guard let tailInstruction = block.instructions.last else {
                continue
            }
            let callInfo = extractCallInfo(tailInstruction.instruction)
            guard let callInfo,
                  isSuspendCall(
                      symbol: callInfo.symbol,
                      callee: callInfo.callee,
                      suspendFunctionSymbols: suspendFunctionSymbols,
                      suspendFunctionNames: suspendFunctionNames,
                      runtimeSuspendCallNames: runtimeSuspendCallNames
                  )
            else {
                continue
            }
            let transition = SuspendTransition(
                sourceInstructionIndex: tailInstruction.sourceIndex,
                callResultExpr: callInfo.result,
                suspendingInstructionCallInfo: callInfo
            )
            transitionsByResumeLabel[nextResumeLabel] = transition
            transitionSourceIndexes.insert(tailInstruction.sourceIndex)
        }
        let spillPlan = buildSpillPlan(
            transitionSourceIndexes: transitionSourceIndexes,
            liveOutByInstruction: liveOutByInstruction,
            transitionsByResumeLabel: transitionsByResumeLabel
        )
        return SuspendLoweringPlan(
            stateBlocks: stateBlocks,
            transitionsByResumeLabel: transitionsByResumeLabel,
            spillPlan: spillPlan
        )
    }

    func buildSuspendStateBlocks(
        originalBody: [KIRInstruction],
        suspendFunctionSymbols: Set<SymbolID>,
        suspendFunctionNames: Set<InternedString>,
        runtimeSuspendCallNames: Set<InternedString>
    ) -> [SuspendStateBlock] {
        let cfgBlocks = buildControlFlowBlocks(originalBody)
        guard !cfgBlocks.isEmpty else {
            return [SuspendStateBlock(resumeLabel: 0, instructions: [])]
        }

        let reachableOrder = reachableBlockOrder(cfgBlocks: cfgBlocks)

        var blocks: [SuspendStateBlock] = []
        var currentResumeLabel: Int64 = 0
        var nextResumeLabel: Int64 = 1

        for blockID in reachableOrder {
            let cfgBlock = cfgBlocks[blockID]
            var chunk: [IndexedInstruction] = []
            chunk.reserveCapacity(cfgBlock.instructions.count)

            for indexed in cfgBlock.instructions {
                chunk.append(indexed)

                let callInfo = extractCallInfo(indexed.instruction)
                guard let callInfo else {
                    continue
                }
                guard isSuspendCall(
                    symbol: callInfo.symbol,
                    callee: callInfo.callee,
                    suspendFunctionSymbols: suspendFunctionSymbols,
                    suspendFunctionNames: suspendFunctionNames,
                    runtimeSuspendCallNames: runtimeSuspendCallNames
                ) else {
                    continue
                }

                blocks.append(
                    SuspendStateBlock(
                        resumeLabel: currentResumeLabel,
                        instructions: chunk
                    )
                )
                chunk = []
                currentResumeLabel = nextResumeLabel
                nextResumeLabel += 1
            }

            if !chunk.isEmpty {
                blocks.append(
                    SuspendStateBlock(
                        resumeLabel: currentResumeLabel,
                        instructions: chunk
                    )
                )
                currentResumeLabel = nextResumeLabel
                nextResumeLabel += 1
            }
        }

        if blocks.isEmpty {
            return [SuspendStateBlock(resumeLabel: 0, instructions: [])]
        }
        return blocks
    }

    func buildControlFlowBlocks(_ instructions: [KIRInstruction]) -> [CFGBlock] {
        guard !instructions.isEmpty else {
            return []
        }
        if let leanBlocks = leanControlFlowBlocks(instructions) {
            return leanBlocks
        }

        var labelToInstructionIndex: [Int32: Int] = [:]
        for (index, instruction) in instructions.enumerated() {
            if case let .label(labelID) = instruction {
                labelToInstructionIndex[labelID] = index
            }
        }

        let leaders = computeLeaders(
            instructions: instructions,
            labelToInstructionIndex: labelToInstructionIndex
        )

        let sortedLeaders = leaders.sorted()
        var ranges: [(start: Int, end: Int)] = []
        ranges.reserveCapacity(sortedLeaders.count)
        for (index, start) in sortedLeaders.enumerated() {
            let end = index + 1 < sortedLeaders.count ? sortedLeaders[index + 1] : instructions.count
            if start < end {
                ranges.append((start: start, end: end))
            }
        }
        guard !ranges.isEmpty else {
            return []
        }

        var instructionToBlock: [Int: Int] = [:]
        for (blockID, range) in ranges.enumerated() {
            for instructionIndex in range.start ..< range.end {
                instructionToBlock[instructionIndex] = blockID
            }
        }

        var blocks: [CFGBlock] = []
        blocks.reserveCapacity(ranges.count)

        for (blockID, range) in ranges.enumerated() {
            let blockInstructions = (range.start ..< range.end).map { index in
                IndexedInstruction(sourceIndex: index, instruction: instructions[index])
            }
            let successors = computeBlockSuccessors(
                terminator: blockInstructions.last?.instruction,
                blockID: blockID,
                totalBlocks: ranges.count,
                labelToInstructionIndex: labelToInstructionIndex,
                instructionToBlock: instructionToBlock
            )
            blocks.append(
                CFGBlock(
                    instructions: blockInstructions,
                    successors: successors
                )
            )
        }

        return blocks
    }

    func leanControlFlowBlocks(_ instructions: [KIRInstruction]) -> [CFGBlock]? {
        guard let input = controlFlowInput(instructions),
              let output = LeanControlFlowBlockPlanner.plan(input),
              output.count >= 2 + instructions.count,
              let totalBlocks = Int(exactly: output[0]),
              let edgeCount = Int(exactly: output[1]),
              edgeCount <= (Int.max - 2 - instructions.count) / 2,
              output.count == 2 + instructions.count + edgeCount * 2
        else { return nil }

        var assignments: [Int] = []
        assignments.reserveCapacity(instructions.count)
        for index in instructions.indices {
            guard let assignment = Int(exactly: output[2 + index]) else { return nil }
            assignments.append(assignment)
        }
        guard validateBlockAssignments(assignments, totalBlocks: totalBlocks) else { return nil }

        var groupedIndexes: [[Int]] = Array(repeating: [], count: totalBlocks)
        for (index, block) in assignments.enumerated() {
            groupedIndexes[block].append(index)
        }
        var successorLists: [[Int]] = Array(repeating: [], count: totalBlocks)
        let edgeBase = 2 + instructions.count
        for edgeIndex in 0..<edgeCount {
            guard let source = Int(exactly: output[edgeBase + edgeIndex * 2]),
                  let target = Int(exactly: output[edgeBase + edgeIndex * 2 + 1]),
                  source < totalBlocks, target < totalBlocks
            else { return nil }
            successorLists[source].append(target)
        }

        return groupedIndexes.enumerated().map { blockID, indexes in
            CFGBlock(
                instructions: indexes.map { index in
                    IndexedInstruction(sourceIndex: index, instruction: instructions[index])
                },
                successors: successorLists[blockID]
            )
        }
    }

    private func controlFlowInput(_ instructions: [KIRInstruction]) -> [UInt64]? {
        var input: [UInt64] = [UInt64(instructions.count)]
        input.reserveCapacity(1 + instructions.count * 2)
        for instruction in instructions {
            let kind: UInt64
            let target: Int32
            switch instruction {
            case let .label(label):
                kind = 1
                target = label
            case let .jump(label):
                kind = 2
                target = label
            case let .jumpIfEqual(_, _, label):
                kind = 3
                target = label
            case let .jumpIfNotNull(_, label):
                kind = 3
                target = label
            case .returnUnit, .returnValue, .returnIfEqual, .rethrow:
                kind = 4
                target = 0
            default:
                kind = 0
                target = 0
            }
            guard target >= 0 else { return nil }
            input.append(kind)
            input.append(UInt64(bitPattern: Int64(target)))
        }
        return input
    }

    private func validateBlockAssignments(_ assignments: [Int], totalBlocks: Int) -> Bool {
        guard totalBlocks == (assignments.last.map { $0 + 1 } ?? 0) else { return false }
        var expectedNextBlock = 0
        for (index, assignment) in assignments.enumerated() {
            guard assignment >= 0, assignment < totalBlocks else { return false }
            if index == 0 {
                guard assignment == 0 else { return false }
            } else if assignment == expectedNextBlock + 1 {
                expectedNextBlock = assignment
            } else {
                guard assignment == expectedNextBlock else { return false }
            }
        }
        return true
    }

    private func computeLeaders(
        instructions: [KIRInstruction],
        labelToInstructionIndex: [Int32: Int]
    ) -> Set<Int> {
        var leaders: Set = [0]
        for (index, instruction) in instructions.enumerated() {
            switch instruction {
            case .label:
                leaders.insert(index)
            case let .jump(target), let .jumpIfEqual(_, _, target), let .jumpIfNotNull(_, target):
                if let targetIndex = labelToInstructionIndex[target] {
                    leaders.insert(targetIndex)
                }
                if index + 1 < instructions.count {
                    leaders.insert(index + 1)
                }
            case .returnUnit, .returnValue, .returnIfEqual, .rethrow:
                if index + 1 < instructions.count {
                    leaders.insert(index + 1)
                }
            default:
                continue
            }
        }
        return leaders
    }

    private func computeBlockSuccessors(
        terminator: KIRInstruction?,
        blockID: Int,
        totalBlocks: Int,
        labelToInstructionIndex: [Int32: Int],
        instructionToBlock: [Int: Int]
    ) -> [Int] {
        var successors: [Int] = []
        switch terminator {
        case let .some(.jump(target)):
            if let targetInstruction = labelToInstructionIndex[target],
               let targetBlock = instructionToBlock[targetInstruction]
            {
                successors.append(targetBlock)
            }

        case let .some(.jumpIfEqual(_, _, target)):
            if let targetInstruction = labelToInstructionIndex[target],
               let targetBlock = instructionToBlock[targetInstruction]
            {
                successors.append(targetBlock)
            }
            if blockID + 1 < totalBlocks {
                successors.append(blockID + 1)
            }

        case let .some(.jumpIfNotNull(_, target)):
            if let targetInstruction = labelToInstructionIndex[target],
               let targetBlock = instructionToBlock[targetInstruction]
            {
                successors.append(targetBlock)
            }
            if blockID + 1 < totalBlocks {
                successors.append(blockID + 1)
            }

        case .some(.returnUnit), .some(.returnValue), .some(.returnIfEqual), .some(.rethrow):
            break

        default:
            if blockID + 1 < totalBlocks {
                successors.append(blockID + 1)
            }
        }

        var dedupedSuccessors: [Int] = []
        dedupedSuccessors.reserveCapacity(successors.count)
        for successor in successors where !dedupedSuccessors.contains(successor) {
            dedupedSuccessors.append(successor)
        }
        return dedupedSuccessors
    }

    func buildSpillPlan(
        transitionSourceIndexes: Set<Int>,
        liveOutByInstruction: [Int: Set<KIRExprID>],
        transitionsByResumeLabel: [Int64: SuspendTransition]
    ) -> SpillPlan {
        var transitionSourceToExprs: [Int: Set<KIRExprID>] = [:]
        var allSpilledExprs: Set<KIRExprID> = []

        // Each suspend point's own call result is retrieved via
        // kk_coroutine_state_get_completion on resume, so don't spill it at
        // its own source.  However, if that result is still live at a LATER
        // suspend point, it MUST be spilled there — the later suspension
        // overwrites completion with its own result (fixes multi-await bug,
        // e.g. `a.await() + b.await()` returning wrong value).
        var ownResultBySource: [Int: KIRExprID] = [:]
        for transition in transitionsByResumeLabel.values {
            if let expr = transition.callResultExpr {
                ownResultBySource[transition.sourceInstructionIndex] = expr
            }
        }

        for sourceIndex in transitionSourceIndexes {
            var spillExprs = liveOutByInstruction[sourceIndex] ?? []
            if let ownResult = ownResultBySource[sourceIndex] {
                spillExprs.remove(ownResult)
            }
            transitionSourceToExprs[sourceIndex] = spillExprs
            allSpilledExprs.formUnion(spillExprs)
        }

        let sortedSpilledExprs = allSpilledExprs.sorted { lhs, rhs in
            lhs.rawValue < rhs.rawValue
        }
        var slotByExpr: [KIRExprID: Int64] = [:]
        slotByExpr.reserveCapacity(sortedSpilledExprs.count)
        for (slot, expr) in sortedSpilledExprs.enumerated() {
            slotByExpr[expr] = Int64(slot)
        }

        var exprsByTransitionSource: [Int: [KIRExprID]] = [:]
        exprsByTransitionSource.reserveCapacity(transitionSourceToExprs.count)
        for (sourceIndex, exprs) in transitionSourceToExprs {
            exprsByTransitionSource[sourceIndex] = exprs.sorted { lhs, rhs in
                lhs.rawValue < rhs.rawValue
            }
        }

        return SpillPlan(
            slotByExpr: slotByExpr,
            exprsByTransitionSource: exprsByTransitionSource
        )
    }

    func computeLiveOutByInstruction(
        _ instructions: [KIRInstruction],
        arena: KIRArena
    ) -> [Int: Set<KIRExprID>] {
        computeLiveSetsByInstruction(instructions, arena: arena).liveOut
    }

    func computeLiveSetsByInstruction(
        _ instructions: [KIRInstruction],
        arena: KIRArena
    ) -> (liveIn: [Int: Set<KIRExprID>], liveOut: [Int: Set<KIRExprID>]) {
        guard !instructions.isEmpty else {
            return ([:], [:])
        }

        var labelToInstructionIndex: [Int32: Int] = [:]
        for (index, instruction) in instructions.enumerated() {
            if case let .label(labelID) = instruction {
                labelToInstructionIndex[labelID] = index
            }
        }

        var successorsByInstruction = Array(repeating: [Int](), count: instructions.count)
        var useByInstruction = Array(repeating: Set<KIRExprID>(), count: instructions.count)
        var defByInstruction = Array(repeating: Set<KIRExprID>(), count: instructions.count)

        for (index, instruction) in instructions.enumerated() {
            let successors = instructionSuccessors(
                at: index,
                instruction: instruction,
                totalInstructions: instructions.count,
                labelToInstructionIndex: labelToInstructionIndex
            )
            successorsByInstruction[index] = successors
            var uses = usedExprIDs(in: instruction)
            // The suspend-call-site rewrite later replaces launcher calls
            // (launch/async/produce/runTest/sequence-build) with a fresh
            // continuation plus kk_coroutine_launcher_arg_set stores that read
            // the callable's captured exprs. Those uses are not in the original
            // body, so mark the capture arguments live here — otherwise a
            // capture first stored pre-suspend and read post-resume is never
            // spilled and reloads as 0.
            switch instruction {
            case let .call(_, _, arguments, _, _, _, _, _):
                for argument in arguments {
                    if let captures = arena.callableValueInfo(for: argument)?.captureArguments {
                        uses.formUnion(captures)
                    }
                }
            case let .virtualCall(_, _, receiver, arguments, _, _, _, _):
                for argument in [receiver] + arguments {
                    if let captures = arena.callableValueInfo(for: argument)?.captureArguments {
                        uses.formUnion(captures)
                    }
                }
            default:
                break
            }
            useByInstruction[index] = uses
            defByInstruction[index] = definedExprIDs(in: instruction)
        }

        let expressionIDs = Set(useByInstruction.flatMap { $0 } + defByInstruction.flatMap { $0 })
            .sorted { $0.rawValue < $1.rawValue }
        var denseIndexByExprID: [KIRExprID: UInt] = [:]
        for (index, expressionID) in expressionIDs.enumerated() {
            denseIndexByExprID[expressionID] = UInt(index)
        }

        let result = LeanParser.computeCoroutineLiveness(
            successors: successorsByInstruction.map { $0.map(UInt.init) },
            uses: useByInstruction.map { set in
                set.sorted { $0.rawValue < $1.rawValue }.compactMap { denseIndexByExprID[$0] }
            },
            defs: defByInstruction.map { set in
                set.sorted { $0.rawValue < $1.rawValue }.compactMap { denseIndexByExprID[$0] }
            },
            variableCount: expressionIDs.count
        )
        guard let result else {
            preconditionFailure("Lean coroutine liveness is unavailable")
        }

        func decode(_ rows: [[UInt]]) -> [Int: Set<KIRExprID>] {
            Dictionary(uniqueKeysWithValues: rows.enumerated().map { index, row in
                (index, Set(row.compactMap { denseIndex in
                    guard let index = Int(exactly: denseIndex), expressionIDs.indices.contains(index) else {
                        return nil
                    }
                    return expressionIDs[index]
                }))
            })
        }

        return (decode(result.liveIn), decode(result.liveOut))
    }

    func instructionSuccessors(
        at index: Int,
        instruction: KIRInstruction,
        totalInstructions: Int,
        labelToInstructionIndex: [Int32: Int]
    ) -> [Int] {
        let fallthroughSuccessors = index + 1 < totalInstructions ? [index + 1] : []
        switch instruction {
        case let .jump(target):
            guard let targetIndex = labelToInstructionIndex[target] else {
                return []
            }
            return [targetIndex]

        case let .jumpIfEqual(_, _, target):
            var successors = fallthroughSuccessors
            if let targetIndex = labelToInstructionIndex[target],
               !successors.contains(targetIndex)
            {
                successors.append(targetIndex)
            }
            return successors

        case let .jumpIfNotNull(_, target):
            var successors = fallthroughSuccessors
            if let targetIndex = labelToInstructionIndex[target],
               !successors.contains(targetIndex)
            {
                successors.append(targetIndex)
            }
            return successors

        case .returnUnit, .returnValue, .rethrow:
            return []

        case .returnIfEqual:
            return fallthroughSuccessors

        default:
            return fallthroughSuccessors
        }
    }

    func usedExprIDs(in instruction: KIRInstruction) -> Set<KIRExprID> {
        switch instruction {
        case let .jumpIfEqual(lhs, rhs, _):
            Set([lhs, rhs])
        case let .binary(_, lhs, rhs, _):
            Set([lhs, rhs])
        case let .call(_, _, arguments, _, _, _, _, _):
            Set(arguments)
        case let .virtualCall(_, _, receiver, arguments, _, _, _, _):
            Set([receiver] + arguments)
        case let .returnIfEqual(lhs, rhs):
            Set([lhs, rhs])
        case let .returnValue(value):
            Set([value])
        case let .jumpIfNotNull(value, _):
            Set([value])
        case let .copy(from, _):
            Set([from])
        case let .storeGlobal(value, _):
            Set([value])
        case let .rethrow(value):
            Set([value])
        default:
            []
        }
    }

    func definedExprIDs(in instruction: KIRInstruction) -> Set<KIRExprID> {
        switch instruction {
        case let .constValue(result, _):
            return Set([result])
        case let .binary(_, _, _, result):
            return Set([result])
        case let .call(_, _, _, result, _, thrownResult, _, _):
            var ids = Set<KIRExprID>()
            if let result { ids.insert(result) }
            if let thrownResult { ids.insert(thrownResult) }
            return ids
        case let .virtualCall(_, _, _, _, result, _, thrownResult, _):
            var ids = Set<KIRExprID>()
            if let result { ids.insert(result) }
            if let thrownResult { ids.insert(thrownResult) }
            return ids
        case let .copy(_, to):
            return Set([to])
        case let .loadGlobal(result, _):
            return Set([result])
        default:
            return []
        }
    }

    func appendIntLiteralExpr(
        _ value: Int64,
        intType: TypeID?,
        module: KIRModule,
        lowered: inout KIRLoweringEmitContext
    ) -> KIRExprID {
        let expr = module.arena.appendTemporary(type: intType
        )
        lowered.append(.constValue(result: expr, value: .intLiteral(value)))
        return expr
    }

    func reachableBlockOrder(cfgBlocks: [CFGBlock]) -> [Int] {
        guard !cfgBlocks.isEmpty else {
            return []
        }
        if let order = LeanParser.coroutineReachableBlockOrder(cfgBlocks.map(\.successors)) {
            return order
        }
        var stack = [0]
        var visited: Set<Int> = []

        while let blockID = stack.popLast() {
            guard visited.insert(blockID).inserted else {
                continue
            }
            let successors = cfgBlocks[blockID].successors
            for successor in successors.reversed() {
                stack.append(successor)
            }
        }
        return cfgBlocks.indices.filter { visited.contains($0) }
    }

    struct CallInfo {
        let symbol: SymbolID?
        let callee: InternedString
        let arguments: [KIRExprID]
        let result: KIRExprID?
        let canThrow: Bool
        let thrownResult: KIRExprID?
        let isVirtual: Bool
        let isSuperCall: Bool
        let originalInstruction: KIRInstruction
    }

    func extractCallInfo(_ instruction: KIRInstruction) -> CallInfo? {
        switch instruction {
        case let .call(symbol, callee, arguments, result, canThrow, thrownResult, isSuperCall, _):
            CallInfo(
                symbol: symbol,
                callee: callee,
                arguments: arguments,
                result: result,
                canThrow: canThrow,
                thrownResult: thrownResult,
                isVirtual: false,
                isSuperCall: isSuperCall,
                originalInstruction: instruction
            )
        case let .virtualCall(symbol, callee, _, arguments, result, canThrow, thrownResult, _):
            CallInfo(
                symbol: symbol,
                callee: callee,
                arguments: arguments,
                result: result,
                canThrow: canThrow,
                thrownResult: thrownResult,
                isVirtual: true,
                isSuperCall: false,
                originalInstruction: instruction
            )
        default:
            nil
        }
    }

    func isSuspendCall(
        symbol: SymbolID?,
        callee: InternedString,
        suspendFunctionSymbols: Set<SymbolID>,
        suspendFunctionNames: Set<InternedString>,
        runtimeSuspendCallNames: Set<InternedString>
    ) -> Bool {
        if let symbol, suspendFunctionSymbols.contains(symbol) {
            return true
        }
        if suspendFunctionNames.contains(callee) {
            return true
        }
        return runtimeSuspendCallNames.contains(callee)
    }

    /// KUU-3719: a suspend function whose suspending calls all sit in tail
    /// position owns no `ContinuationImpl` of its own on JVM — its suspend
    /// points bind the *caller's* continuation instead, so
    /// `suspendCoroutine`'s `intercepted()` resolves on the nearest ancestor
    /// frame that does own a machine. Such a callee is interception-
    /// transparent: the child continuation created for its direct calls
    /// shares the caller's interception rather than counting a second
    /// `interceptContinuation`.
    ///
    /// A suspending call is in tail position when every CFG path after it
    /// only carries the call's result through copies / runtime conversions
    /// into a `returnValue` — any other computation, another suspend call,
    /// or a discarded result means the function owns a resumption point and
    /// therefore a real machine on JVM.
    func isInterceptionTransparentBody(
        originalBody: [KIRInstruction],
        interner: StringInterner,
        suspendFunctionSymbols: Set<SymbolID>,
        suspendFunctionNames: Set<InternedString>,
        runtimeSuspendCallNames: Set<InternedString>
    ) -> Bool {
        var labelToInstructionIndex: [Int32: Int] = [:]
        for (index, instruction) in originalBody.enumerated() {
            if case let .label(labelID) = instruction {
                labelToInstructionIndex[labelID] = index
            }
        }

        var sawSuspendCall = false
        for (index, instruction) in originalBody.enumerated() {
            guard let callInfo = extractCallInfo(instruction),
                  isSuspendCall(
                      symbol: callInfo.symbol,
                      callee: callInfo.callee,
                      suspendFunctionSymbols: suspendFunctionSymbols,
                      suspendFunctionNames: suspendFunctionNames,
                      runtimeSuspendCallNames: runtimeSuspendCallNames
                  )
            else {
                continue
            }
            sawSuspendCall = true

            var derived: Set<KIRExprID> = []
            if let result = callInfo.result {
                derived.insert(result)
            }
            var suspendedTokens: Set<KIRExprID> = []
            var stack = instructionSuccessors(
                at: index,
                instruction: instruction,
                totalInstructions: originalBody.count,
                labelToInstructionIndex: labelToInstructionIndex
            )
            var visited: Set<Int> = []
            var isTailCall = true
            while let next = stack.popLast(), isTailCall {
                guard visited.insert(next).inserted else {
                    continue
                }
                let nextInstruction = originalBody[next]
                if let nextCallInfo = extractCallInfo(nextInstruction) {
                    guard !nextCallInfo.isVirtual,
                          nextCallInfo.symbol == nil,
                          !isSuspendCall(
                              symbol: nextCallInfo.symbol,
                              callee: nextCallInfo.callee,
                              suspendFunctionSymbols: suspendFunctionSymbols,
                              suspendFunctionNames: suspendFunctionNames,
                              runtimeSuspendCallNames: runtimeSuspendCallNames
                          )
                    else {
                        isTailCall = false
                        break
                    }
                    let calleeName = interner.resolve(nextCallInfo.callee)
                    if calleeName == "kk_coroutine_suspended" {
                        if let token = nextCallInfo.result {
                            suspendedTokens.insert(token)
                        }
                    } else {
                        guard isTailResultConversionCallee(calleeName),
                              nextCallInfo.arguments.contains(where: { derived.contains($0) }),
                              let nextResult = nextCallInfo.result
                        else {
                            isTailCall = false
                            break
                        }
                        derived.insert(nextResult)
                    }
                    stack.append(contentsOf: instructionSuccessors(
                        at: next,
                        instruction: nextInstruction,
                        totalInstructions: originalBody.count,
                        labelToInstructionIndex: labelToInstructionIndex
                    ))
                    continue
                }
                switch nextInstruction {
                case .label, .jump, .constValue:
                    stack.append(contentsOf: instructionSuccessors(
                        at: next,
                        instruction: nextInstruction,
                        totalInstructions: originalBody.count,
                        labelToInstructionIndex: labelToInstructionIndex
                    ))
                case let .jumpIfEqual(lhs, rhs, _):
                    if suspendedTokens.contains(lhs) || suspendedTokens.contains(rhs) {
                        stack.append(contentsOf: instructionSuccessors(
                            at: next,
                            instruction: nextInstruction,
                            totalInstructions: originalBody.count,
                            labelToInstructionIndex: labelToInstructionIndex
                        ))
                    } else {
                        isTailCall = false
                    }
                case let .jumpIfNotNull(value, _):
                    if value == callInfo.thrownResult {
                        stack.append(contentsOf: instructionSuccessors(
                            at: next,
                            instruction: nextInstruction,
                            totalInstructions: originalBody.count,
                            labelToInstructionIndex: labelToInstructionIndex
                        ))
                    } else {
                        isTailCall = false
                    }
                case let .copy(from, to):
                    if derived.contains(from) {
                        derived.insert(to)
                    }
                    stack.append(contentsOf: instructionSuccessors(
                        at: next,
                        instruction: nextInstruction,
                        totalInstructions: originalBody.count,
                        labelToInstructionIndex: labelToInstructionIndex
                    ))
                case let .returnValue(value):
                    isTailCall = derived.contains(value)
                case let .returnIfEqual(lhs, rhs):
                    if suspendedTokens.contains(lhs) || suspendedTokens.contains(rhs) {
                        stack.append(contentsOf: instructionSuccessors(
                            at: next,
                            instruction: nextInstruction,
                            totalInstructions: originalBody.count,
                            labelToInstructionIndex: labelToInstructionIndex
                        ))
                    } else {
                        isTailCall = false
                    }
                case .rethrow:
                    break
                default:
                    isTailCall = false
                }
            }
            if !isTailCall {
                return false
            }
        }
        return sawSuspendCall
    }

    private func isTailResultConversionCallee(_ name: String) -> Bool {
        name.hasPrefix("kk_op_cast")
            || name.hasPrefix("kk_unbox")
            || name.hasPrefix("kk_box")
            || name.hasPrefix("kk_int_narrow")
            || name.hasPrefix("kk_long_narrow")
    }
}
