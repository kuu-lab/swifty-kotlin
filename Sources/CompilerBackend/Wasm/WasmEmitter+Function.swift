import Foundation
import CompilerCore

final class WasmFunctionEmission {
    let ctx: WasmModuleContext
    let function: KIRFunction
    var code = WasmCode()

    var localIndexByExpr: [Int32: Int] = [:]
    var paramLocalBySymbol: [Int32: Int] = [:]
    var scratchLocal = 0
    var nextLocal = 0

    struct LabelInterval {
        let label: Int32
        let open: Int
        let close: Int
        let isLoop: Bool
    }

    var intervals: [LabelInterval] = []
    var activeStack: [Int32] = []

    init(ctx: WasmModuleContext, function: KIRFunction) {
        self.ctx = ctx
        self.function = function
    }

    private var arena: KIRArena { ctx.kir.arena }

    func emitBody() throws -> [UInt8] {
        do {
            try computeIntervals()
            assignLocals()
            try emitStructuredBody()
        } catch let error as WasmEmitterError {
            switch error {
            case .nonLaminarControlFlow:
                intervals.removeAll()
                activeStack.removeAll()
                code = WasmCode()
                localIndexByExpr.removeAll()
                paramLocalBySymbol.removeAll()
                assignLocals(allowLocalReuse: false)
                // Coroutine resume dispatch can enter a loop body from outside its structured block.
                let programCounterLocal = nextLocal
                nextLocal += 1
                try emitDispatcherBody(programCounterLocal: programCounterLocal)
            case .leanBranchDepthUnavailable:
                throw error
            }
        } catch {
            throw error
        }

        var body = WasmCode()
        let localCount = nextLocal - function.params.count
        if localCount > 0 {
            body.u(1)
            body.u(UInt64(localCount))
            body.op(WasmValType.i64.rawValue)
        } else {
            body.u(0)
        }
        body.append(code)
        body.op(WasmOpcode.end)
        return body.bytes
    }

    private func emitStructuredBody() throws {
        var opensAt: [Int: [LabelInterval]] = [:]
        var closesAt: [Int: [LabelInterval]] = [:]
        for interval in intervals {
            opensAt[interval.open, default: []].append(interval)
            closesAt[interval.close, default: []].append(interval)
        }
        for key in opensAt.keys {
            opensAt[key]?.sort { $0.close > $1.close }
        }
        for key in closesAt.keys {
            closesAt[key]?.sort { $0.open > $1.open }
        }

        for index in 0..<function.body.count {
            if let closing = closesAt[index] {
                for _ in closing {
                    _ = activeStack.popLast()
                    code.end()
                }
            }
            if let opening = opensAt[index] {
                for interval in opening {
                    if interval.isLoop {
                        code.openLoop()
                    } else {
                        code.openBlock()
                    }
                    activeStack.append(interval.label)
                }
            }
            try emitInstruction(function.body[index])
        }
        while !activeStack.isEmpty {
            activeStack.removeLast()
            code.end()
        }
    }

    private struct DispatchBlock {
        let start: Int
        let end: Int
    }

    private func emitDispatcherBody(programCounterLocal: Int) throws {
        let bodyCount = function.body.count
        guard bodyCount > 0 else { return }

        var labelPositions: [Int32: Int] = [:]
        var leaders: Set<Int> = [0]
        for (index, instruction) in function.body.enumerated() {
            switch instruction {
            case let .label(label):
                if labelPositions[label] == nil { labelPositions[label] = index }
                leaders.insert(index)
            case .jump, .jumpIfEqual, .jumpIfNotNull:
                if index + 1 < bodyCount { leaders.insert(index + 1) }
            case .rethrow, .returnUnit, .returnValue, .nonLocalReturn, .resumeNonLocalReturn:
                if index + 1 < bodyCount { leaders.insert(index + 1) }
            default:
                break
            }
        }

        let starts = leaders.sorted()
        let blocks = starts.enumerated().map { index, start in
            DispatchBlock(
                start: start,
                end: starts.indices.contains(index + 1) ? starts[index + 1] : bodyCount
            )
        }
        let blockIndexByStart = Dictionary(
            uniqueKeysWithValues: starts.enumerated().map { ($0.element, $0.offset) }
        )
        var blockByLabel: [Int32: Int] = [:]
        for (label, position) in labelPositions {
            guard let blockIndex = blockIndexByStart[position] else {
                throw WasmEmitterError.nonLaminarControlFlow(
                    ctx.interner.resolve(function.name)
                )
            }
            blockByLabel[label] = blockIndex
        }

        code.i64Const(0)
        code.localSet(programCounterLocal)
        code.openLoop()
        code.openBlock()
        for _ in blocks {
            code.openBlock()
        }
        code.localGet(programCounterLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.brTable(Array(0..<blocks.count), defaultDepth: blocks.count)

        for (blockIndex, block) in blocks.enumerated() {
            code.end()
            let dispatchDepth = blocks.count - blockIndex
            for instructionIndex in block.start..<block.end {
                let instruction = function.body[instructionIndex]
                guard instructionIndex == block.end - 1 else {
                    try emitInstruction(instruction)
                    continue
                }

                switch instruction {
                case let .jump(target):
                    try emitDispatcherJump(
                        to: target,
                        blockByLabel: blockByLabel,
                        programCounterLocal: programCounterLocal,
                        branchDepth: dispatchDepth
                    )

                case let .jumpIfEqual(lhs, rhs, target):
                    resolveValue(lhs)
                    resolveValue(rhs)
                    code.op(WasmOpcode.i64Eq)
                    code.openIf()
                    try emitDispatcherJump(
                        to: target,
                        blockByLabel: blockByLabel,
                        programCounterLocal: programCounterLocal,
                        branchDepth: dispatchDepth + 1
                    )
                    code.end()
                    emitDispatcherFallthrough(
                        from: blockIndex,
                        blocks: blocks,
                        programCounterLocal: programCounterLocal,
                        branchDepth: dispatchDepth
                    )

                case let .jumpIfNotNull(value, target):
                    resolveValue(value)
                    code.i64Const(0)
                    code.op(WasmOpcode.i64Ne)
                    resolveValue(value)
                    code.i64Const(WasmModuleContext.WasmLayout.nullSentinel)
                    code.op(WasmOpcode.i64Ne)
                    code.op(WasmOpcode.i32And)
                    code.openIf()
                    try emitDispatcherJump(
                        to: target,
                        blockByLabel: blockByLabel,
                        programCounterLocal: programCounterLocal,
                        branchDepth: dispatchDepth + 1
                    )
                    code.end()
                    emitDispatcherFallthrough(
                        from: blockIndex,
                        blocks: blocks,
                        programCounterLocal: programCounterLocal,
                        branchDepth: dispatchDepth
                    )

                case .rethrow, .returnUnit, .returnValue, .nonLocalReturn, .resumeNonLocalReturn:
                    try emitInstruction(instruction)

                default:
                    try emitInstruction(instruction)
                    emitDispatcherFallthrough(
                        from: blockIndex,
                        blocks: blocks,
                        programCounterLocal: programCounterLocal,
                        branchDepth: dispatchDepth
                    )
                }
            }
        }

        code.end()
        code.end()
        code.i64Const(0)
        code.op(WasmOpcode.return)
    }

    private func emitDispatcherJump(
        to label: Int32,
        blockByLabel: [Int32: Int],
        programCounterLocal: Int,
        branchDepth: Int
    ) throws {
        guard let targetBlock = blockByLabel[label] else {
            throw WasmEmitterError.nonLaminarControlFlow(
                ctx.interner.resolve(function.name)
            )
        }
        code.i64Const(Int64(targetBlock))
        code.localSet(programCounterLocal)
        code.br(branchDepth)
    }

    private func emitDispatcherFallthrough(
        from blockIndex: Int,
        blocks: [DispatchBlock],
        programCounterLocal: Int,
        branchDepth: Int
    ) {
        if blockIndex + 1 < blocks.count {
            code.i64Const(Int64(blockIndex + 1))
            code.localSet(programCounterLocal)
            code.br(branchDepth)
        } else {
            code.i64Const(0)
            code.op(WasmOpcode.return)
        }
    }

    private func assignLocals(allowLocalReuse: Bool = true) {
        nextLocal = function.params.count
        for (index, param) in function.params.enumerated() {
            paramLocalBySymbol[param.symbol.rawValue] = index
        }

        struct Span {
            var first: Int
            var last: Int
        }

        var defs: [Int32: Span] = [:]
        var uses: [Int32: Span] = [:]
        var orderedAssignedIDs: [Int32] = []
        orderedAssignedIDs.reserveCapacity(function.body.count)

        func recordDef(_ id: KIRExprID, at pos: Int) {
            let raw = id.rawValue
            if var span = defs[raw] {
                if pos < span.first { span.first = pos }
                if pos > span.last { span.last = pos }
                defs[raw] = span
            } else {
                defs[raw] = Span(first: pos, last: pos)
                orderedAssignedIDs.append(raw)
            }
        }

        func recordUse(_ id: KIRExprID, at pos: Int) {
            let raw = id.rawValue
            if var span = uses[raw] {
                if pos < span.first { span.first = pos }
                if pos > span.last { span.last = pos }
                uses[raw] = span
            } else {
                uses[raw] = Span(first: pos, last: pos)
            }
        }

        var branchOrLabelPrefix = Array(repeating: 0, count: function.body.count + 1)
        for (pos, instruction) in function.body.enumerated() {
            var isControlFlowBoundary = false
            switch instruction {
            case let .constValue(result, _),
                 let .loadGlobal(result, _):
                recordDef(result, at: pos)
            case let .binary(_, lhs, rhs, result):
                recordUse(lhs, at: pos)
                recordUse(rhs, at: pos)
                recordDef(result, at: pos)
            case let .unary(_, operand, result),
                 let .nullAssert(operand, result):
                recordUse(operand, at: pos)
                recordDef(result, at: pos)
            case let .call(_, _, arguments, result, _, thrownResult, _, _):
                for arg in arguments { recordUse(arg, at: pos) }
                if let result { recordDef(result, at: pos) }
                if let thrownResult { recordDef(thrownResult, at: pos) }
            case let .virtualCall(_, _, receiver, arguments, result, _, thrownResult, _):
                recordUse(receiver, at: pos)
                for arg in arguments { recordUse(arg, at: pos) }
                if let result { recordDef(result, at: pos) }
                if let thrownResult { recordDef(thrownResult, at: pos) }
            case let .copy(from, to):
                recordUse(from, at: pos)
                recordDef(to, at: pos)
            case let .storeGlobal(value, _),
                 let .rethrow(value),
                 let .returnValue(value),
                 let .resumeNonLocalReturn(value):
                recordUse(value, at: pos)
            case let .returnIfEqual(lhs, rhs):
                recordUse(lhs, at: pos)
                recordUse(rhs, at: pos)
            case let .nonLocalReturn(value, _):
                if let value { recordUse(value, at: pos) }
            case let .jumpIfEqual(lhs, rhs, _):
                recordUse(lhs, at: pos)
                recordUse(rhs, at: pos)
                isControlFlowBoundary = true
            case let .jumpIfNotNull(value, _):
                recordUse(value, at: pos)
                isControlFlowBoundary = true
            case .label, .jump:
                isControlFlowBoundary = true
            case .nop, .beginBlock, .endBlock, .returnUnit,
                 .beginNonLocalReturnScope, .endNonLocalReturnScope,
                 .beginFinallyCleanup, .endFinallyCleanup,
                 .beginFinallyGuard, .endFinallyGuard:
                break
            }
            branchOrLabelPrefix[pos + 1] = branchOrLabelPrefix[pos] + (isControlFlowBoundary ? 1 : 0)
        }

        let bodyCount = function.body.count
        let loops = intervals.filter(\.isLoop)
        var startsAt = Array(repeating: [(end: Int, id: Int32)](), count: bodyCount + 1)

        for raw in orderedAssignedIDs {
            let def = defs[raw]!
            var start = def.first
            var end = def.last
            var hasUseBeforeDef = false
            if let use = uses[raw] {
                if use.first < start { start = use.first }
                if use.last > end { end = use.last }
                if use.first < def.first { hasUseBeforeDef = true }
            }
            let crossesBranchOrLabel = branchOrLabelPrefix[end + 1] > branchOrLabelPrefix[start]
            var coveredByLoop = false
            for loop in loops {
                if start <= loop.close && end >= loop.open {
                    coveredByLoop = true
                    if start < loop.open || hasUseBeforeDef || crossesBranchOrLabel {
                        if loop.open < start { start = loop.open }
                        if loop.close > end { end = loop.close }
                    }
                }
            }
            if hasUseBeforeDef && !coveredByLoop {
                start = 0
                end = bodyCount
            }
            startsAt[start].append((end: end, id: raw))
        }

        // Reuse dead locals across disjoint lifetime intervals so large
        // synthetic reflection initializers stay under WebAssembly engines'
        // 50,000-local limit.
        if allowLocalReuse {
            var expireAt = Array(repeating: [Int](), count: bodyCount + 1)
            var freeLocals: [Int] = []
            for pos in 0...bodyCount {
                for interval in startsAt[pos] {
                    let local: Int
                    if let reused = freeLocals.popLast() {
                        local = reused
                    } else {
                        local = nextLocal
                        nextLocal += 1
                    }
                    localIndexByExpr[interval.id] = local
                    expireAt[interval.end].append(local)
                }
                for expired in expireAt[pos] {
                    freeLocals.append(expired)
                }
            }
        } else {
            for intervalsStartingAtPosition in startsAt {
                for interval in intervalsStartingAtPosition {
                    localIndexByExpr[interval.id] = nextLocal
                    nextLocal += 1
                }
            }
        }

        scratchLocal = nextLocal
        nextLocal += 8
    }

    private func computeIntervals() throws {
        var labelPositions: [Int32: Int] = [:]
        var branches: [(pos: Int, target: Int32)] = []
        for (index, instruction) in function.body.enumerated() {
            switch instruction {
            case let .label(label):
                if labelPositions[label] == nil { labelPositions[label] = index }
            case let .jump(target):
                branches.append((index, target))
            case let .jumpIfEqual(_, _, target):
                branches.append((index, target))
            case let .jumpIfNotNull(_, target):
                branches.append((index, target))
            default:
                break
            }
        }
        for (label, position) in labelPositions {
            let targets = branches.filter { $0.target == label }
            guard !targets.isEmpty else { continue }
            let backward = targets.filter { $0.pos > position }
            let forward = targets.filter { $0.pos < position }
            if !backward.isEmpty, !forward.isEmpty {
                throw WasmEmitterError.nonLaminarControlFlow(
                    ctx.interner.resolve(function.name)
                )
            }
            if !backward.isEmpty {
                let close = backward.map(\.pos).max()! + 1
                intervals.append(LabelInterval(label: label, open: position, close: close, isLoop: true))
            } else {
                let open = forward.map(\.pos).min()!
                intervals.append(LabelInterval(label: label, open: open, close: position, isLoop: false))
            }
        }
        var changed = true
        while changed {
            changed = false
            for i in 0..<intervals.count {
                for j in 0..<intervals.count where i != j {
                    let a = intervals[i]
                    let b = intervals[j]
                    // Never move a loop's open: its header is the continue
                    // target. A forward block may still swallow a whole loop
                    // (a `br` to it from inside is then a break).
                    guard !b.isLoop else { continue }
                    if a.open < b.open, b.open < a.close, a.close < b.close {
                        intervals[j] = LabelInterval(
                            label: b.label, open: a.open, close: b.close, isLoop: false
                        )
                        changed = true
                    }
                }
            }
        }
        let sorted = intervals.sorted {
            $0.open == $1.open ? $0.close > $1.close : $0.open < $1.open
        }
        var stack: [LabelInterval] = []
        for interval in sorted {
            while let top = stack.last, top.close <= interval.open {
                stack.removeLast()
            }
            if let top = stack.last, interval.close > top.close {
                throw WasmEmitterError.nonLaminarControlFlow(
                    ctx.interner.resolve(function.name)
                )
            }
            stack.append(interval)
        }
    }

    private func branchDepth(to label: Int32) throws -> Int {
        let depth: Int?
        do {
            depth = try LeanWasmBranchDepth.depth(for: label, in: activeStack)
        } catch {
            throw WasmEmitterError.leanBranchDepthUnavailable(
                ctx.interner.resolve(function.name)
            )
        }
        guard let depth else {
            throw WasmEmitterError.nonLaminarControlFlow(
                ctx.interner.resolve(function.name)
            )
        }
        return depth
    }

    func resolveValue(_ id: KIRExprID) {
        if let local = localIndexByExpr[id.rawValue] {
            code.localGet(local)
            return
        }
        emitExprValue(arena.expr(id), for: id)
    }

    private func emitExprValue(_ expr: KIRExprKind?, for id: KIRExprID) {
        switch expr {
        case let .intLiteral(value), let .longLiteral(value):
            code.i64Const(value)
        case let .uintLiteral(value), let .ulongLiteral(value):
            code.i64Const(Int64(bitPattern: value))
        case let .floatLiteral(value):
            code.i64Const(Int64(Float(value).bitPattern))
        case let .doubleLiteral(value):
            code.i64Const(Int64(bitPattern: value.bitPattern))
        case let .charLiteral(value):
            code.i64Const(Int64(value))
        case let .boolLiteral(value):
            code.i64Const(value ? 1 : 0)
        case let .stringLiteral(literal):
            emitStringLiteral(literal)
        case let .symbolRef(symbol):
            emitSymbolRef(symbol)
        case let .externSymbolAddress(name):
            emitExternSymbolAddress(name)
        case let .temporary(raw):
            code.i64Const(Int64(raw))
        case .null:
            code.i64Const(nullRepresentation(for: id))
        case .unit, nil:
            code.i64Const(0)
        }
    }

    private func nullRepresentation(for id: KIRExprID) -> Int64 {
        if let type = arena.exprType(id),
           let types = ctx.types,
           case .classType = types.kind(of: type)
        {
            return 0
        }
        return WasmModuleContext.WasmLayout.nullSentinel
    }

    private func emitSymbolRef(_ symbol: SymbolID) {
        if let param = paramLocalBySymbol[symbol.rawValue] {
            code.localGet(param)
            return
        }
        if let global = ctx.globalIndexBySymbol[symbol] {
            code.globalGet(global)
            return
        }
        if let functionIndex = ctx.functionIndexBySymbol[symbol] {
            let slot = ctx.module.tableSlot(forFunction: functionIndex)
            code.i64Const(Int64(slot))
            return
        }
        // Library member implementations reach vtable/itable registrations
        // as symbolRefs without a materialized function — map known stdlib
        // members onto their wasm helpers so the slot stays callable.
        if let thunk = ctx.memberThunkInfo(for: symbol) {
            let helperIndex = ctx.emittedHelperIndex(
                for: thunk.helper, argumentCount: thunk.arity
            )
            code.i64Const(Int64(ctx.module.tableSlot(forFunction: helperIndex)))
            return
        }
        code.i64Const(Int64(max(1, symbol.rawValue)))
    }

    private func emitExternSymbolAddress(_ name: InternedString) {
        let resolved = ctx.interner.resolve(name)
        for (symbol, functionIndex) in ctx.functionIndexBySymbol {
            if ctx.symbols?.externalLinkName(for: symbol) == resolved {
                if ProcessInfo.processInfo.environment["KSWIFTK_WASM_EXTERN_TRACE"] != nil {
                    FileHandle.standardError.write(
                        "extern '\(resolved)' -> symbol \(symbol.rawValue) slot \(ctx.module.tableSlot(forFunction: functionIndex))\n".data(using: .utf8)!)
                }
                code.i64Const(Int64(ctx.module.tableSlot(forFunction: functionIndex)))
                return
            }
        }
        // Synthesized module functions (`kk_closure_thunk_adapter_*` etc.)
        // register under their decl name rather than the `kk_fn_` link name —
        // demangle (and un-escape `_`→`__`) to find them in the name/arity
        // table. Only a unique match is safe to call.
        if resolved.hasPrefix("kk_fn_"),
           let inner = WasmModuleContext.demangleKkFnName(resolved) {
            var candidates = [inner]
            if !inner.hasPrefix("__"), inner.contains("__") {
                candidates.append(inner.replacingOccurrences(of: "__", with: "_"))
            }
            var match: Int?
            var ambiguous = false
            for candidate in candidates {
                for (key, index) in ctx.functionIndexByNameArity
                where key.hasPrefix("\(candidate)/") {
                    if let existing = match, existing != index { ambiguous = true }
                    match = index
                }
            }
            if let match, !ambiguous {
                if ProcessInfo.processInfo.environment["KSWIFTK_WASM_EXTERN_TRACE"] != nil {
                    FileHandle.standardError.write(
                        "extern '\(resolved)' -> decl \(match) slot \(ctx.module.tableSlot(forFunction: match))\n".data(using: .utf8)!)
                }
                code.i64Const(Int64(ctx.module.tableSlot(forFunction: match)))
                return
            }
        }
        // The member's body wasn't materialized — demangle `kk_fn_<name>_*`
        // link names and fall back to an emitted helper so the registered
        // table slot dispatches instead of silently staying 0. Itable
        // registrations always take the receiver as arg0, matching each
        // helper's signature.
        if resolved.hasPrefix("kk_fn_"),
           let helper = ctx.externLinkNameHelper(forLinkName: resolved)
        {
            let helperIndex = ctx.emittedHelperIndex(
                for: helper.name, argumentCount: helper.arity
            )
            if ProcessInfo.processInfo.environment["KSWIFTK_WASM_EXTERN_TRACE"] != nil {
                FileHandle.standardError.write(
                    "extern '\(resolved)' -> helper '\(helper.name)' slot \(ctx.module.tableSlot(forFunction: helperIndex))\n".data(using: .utf8)!)
            }
            code.i64Const(Int64(ctx.module.tableSlot(forFunction: helperIndex)))
            return
        }
        if ProcessInfo.processInfo.environment["KSWIFTK_WASM_EXTERN_TRACE"] != nil {
            FileHandle.standardError.write(
                "extern '\(resolved)' -> 0 (unresolved)\n".data(using: .utf8)!)
        }
        code.i64Const(0)
    }

    /// Materializes a flat String object {data, length, byteCount, hash} whose
    /// UTF-8 bytes live in an active data segment.
    private func emitStringLiteral(_ literal: InternedString) {
        let offset = stringOffset(for: literal)
        let string = ctx.interner.resolve(literal)
        code.i64Const(offset)
        code.i64Const(Int64(Array(string.utf8).count))
        code.call(ctx.emittedHelperIndex(for: "__kk_string_literal_from_utf8", argumentCount: 2))
    }

    private func stringOffset(for literal: InternedString) -> Int64 {
        if let existing = ctx.stringOffsetByLiteral[literal] { return existing }
        let string = ctx.interner.resolve(literal)
        let bytes = Array(string.utf8)
        let offset = ctx.dataCursor
        ctx.dataCursor += Int64(bytes.count)
        ctx.stringOffsetByLiteral[literal] = offset
        ctx.module.addDataSegment(offset: offset, bytes: bytes)
        return offset
    }

    private func emitThrownCheck(thrownResult: KIRExprID?) {
        if let thrownResult, let local = localIndexByExpr[thrownResult.rawValue] {
            code.globalGet(ctx.thrownGlobal)
            code.localSet(local)
            code.i64Const(0)
            code.globalSet(ctx.thrownGlobal)
            return
        }
        code.globalGet(ctx.thrownGlobal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.elseBranch()
        code.i64Const(0)
        code.op(WasmOpcode.return)
        code.end()
    }

    private func emitCallResult(result: KIRExprID?, canThrow: Bool, thrownResult: KIRExprID?) {
        if let result, let local = localIndexByExpr[result.rawValue] {
            code.localSet(local)
        } else {
            code.op(WasmOpcode.drop)
        }
        if canThrow {
            emitThrownCheck(thrownResult: thrownResult)
        } else if let thrownResult, let local = localIndexByExpr[thrownResult.rawValue] {
            code.i64Const(0)
            code.localSet(local)
        }
    }

    private func emitInstruction(_ instruction: KIRInstruction) throws {
        switch instruction {
        case .nop, .beginBlock, .endBlock,
             .beginFinallyGuard, .endFinallyGuard,
             .beginFinallyCleanup, .endFinallyCleanup,
             .beginNonLocalReturnScope, .endNonLocalReturnScope:
            break

        case .label:
            break

        case let .constValue(result, value):
            if let local = localIndexByExpr[result.rawValue] {
                emitExprValue(value, for: result)
                code.localSet(local)
            }

        case let .binary(op, lhs, rhs, result):
            resolveValue(lhs)
            resolveValue(rhs)
            emitBinaryOp(op)
            if let local = localIndexByExpr[result.rawValue] {
                code.localSet(local)
            } else {
                code.op(WasmOpcode.drop)
            }

        case let .unary(op, operand, result):
            resolveValue(operand)
            emitUnaryOp(op)
            if let local = localIndexByExpr[result.rawValue] {
                code.localSet(local)
            } else {
                code.op(WasmOpcode.drop)
            }

        case let .nullAssert(operand, result):
            resolveValue(operand)
            if let local = localIndexByExpr[result.rawValue] {
                code.localSet(local)
            } else {
                code.op(WasmOpcode.drop)
            }

        case let .call(symbol, callee, arguments, result, canThrow, thrownResult, _, _):
            emitCall(
                symbol: symbol,
                callee: callee,
                arguments: arguments,
                result: result,
                canThrow: canThrow,
                thrownResult: thrownResult
            )

        case let .virtualCall(_, _, receiver, arguments, result, canThrow, thrownResult, dispatch):
            emitVirtualCall(
                receiver: receiver,
                arguments: arguments,
                result: result,
                canThrow: canThrow,
                thrownResult: thrownResult,
                dispatch: dispatch
            )

        case let .copy(from, to):
            resolveValue(from)
            if let local = localIndexByExpr[to.rawValue] {
                code.localSet(local)
            } else {
                code.op(WasmOpcode.drop)
            }

        case let .storeGlobal(value, symbol):
            resolveValue(value)
            code.globalSet(globalIndex(for: symbol))

        case let .loadGlobal(result, symbol):
            code.globalGet(globalIndex(for: symbol))
            if let local = localIndexByExpr[result.rawValue] {
                code.localSet(local)
            } else {
                code.op(WasmOpcode.drop)
            }

        case let .rethrow(value):
            resolveValue(value)
            code.localTee(scratchLocal)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            // A 0 thrown value means the exception object came from a stubbed
            // constructor; substitute a marker so the throw isn't swallowed.
            code.i64Const(1)
            code.globalSet(ctx.thrownGlobal)
            code.elseBranch()
            code.localGet(scratchLocal)
            code.globalSet(ctx.thrownGlobal)
            code.end()
            code.i64Const(0)
            code.op(WasmOpcode.return)

        case let .returnIfEqual(lhs, rhs):
            resolveValue(lhs)
            resolveValue(rhs)
            code.op(WasmOpcode.i64Eq)
            code.openIf()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()

        case .returnUnit:
            code.i64Const(0)
            code.op(WasmOpcode.return)

        case let .returnValue(value):
            resolveValue(value)
            code.op(WasmOpcode.return)

        case let .nonLocalReturn(value, target):
            if case let .function(targetSymbol) = target, targetSymbol != function.symbol {
                ctx.notes.append(
                    "nonLocalReturn crossing function boundary in '\(ctx.interner.resolve(function.name))' is approximated as a local return"
                )
            }
            if let value {
                resolveValue(value)
            } else {
                code.i64Const(0)
            }
            code.op(WasmOpcode.return)

        case let .resumeNonLocalReturn(value):
            ctx.notes.append(
                "resumeNonLocalReturn in '\(ctx.interner.resolve(function.name))' approximated as local return; finally-based NLR is not yet supported on wasm"
            )
            resolveValue(value)
            code.op(WasmOpcode.return)

        case let .jump(target):
            code.br(try branchDepth(to: target))

        case let .jumpIfEqual(lhs, rhs, target):
            resolveValue(lhs)
            resolveValue(rhs)
            code.op(WasmOpcode.i64Eq)
            code.brIf(try branchDepth(to: target))

        case let .jumpIfNotNull(value, target):
            resolveValue(value)
            code.i64Const(0)
            code.op(WasmOpcode.i64Ne)
            resolveValue(value)
            code.i64Const(WasmModuleContext.WasmLayout.nullSentinel)
            code.op(WasmOpcode.i64Ne)
            code.op(WasmOpcode.i32And)
            code.brIf(try branchDepth(to: target))
        }
    }

    private func globalIndex(for symbol: SymbolID) -> Int {
        if let existing = ctx.globalIndexBySymbol[symbol] { return existing }
        let index = ctx.module.addGlobal(initialValue: 0, name: "$g\(symbol.rawValue)")
        ctx.globalIndexBySymbol[symbol] = index
        return index
    }

    private func emitBinaryOp(_ op: KIRBinaryOp) {
        switch op {
        case .add: code.op(WasmOpcode.i64Add)
        case .subtract: code.op(WasmOpcode.i64Sub)
        case .multiply: code.op(WasmOpcode.i64Mul)
        case .divide: code.op(WasmOpcode.i64DivS)
        case .modulo: code.op(WasmOpcode.i64RemS)
        case .equal: code.op(WasmOpcode.i64Eq); code.i64ExtendFromComparison()
        case .notEqual: code.op(WasmOpcode.i64Ne); code.i64ExtendFromComparison()
        case .lessThan: code.op(WasmOpcode.i64LtS); code.i64ExtendFromComparison()
        case .lessOrEqual: code.op(WasmOpcode.i64LeS); code.i64ExtendFromComparison()
        case .greaterThan: code.op(WasmOpcode.i64GtS); code.i64ExtendFromComparison()
        case .greaterOrEqual: code.op(WasmOpcode.i64GeS); code.i64ExtendFromComparison()
        case .logicalAnd: code.op(WasmOpcode.i64And)
        case .logicalOr: code.op(WasmOpcode.i64Or)
        }
    }

    private func emitUnaryOp(_ op: KIRUnaryOp) {
        switch op {
        case .not:
            code.op(WasmOpcode.i64Eqz)
            code.i64ExtendFromComparison()
        case .unaryPlus:
            break
        case .unaryMinus:
            // 0 - operand: rebuild as a sub since wasm has no negate.
            // The operand was already pushed; re-push 0 below it is not
            // possible, so swap via a scratch local.
            code.localSet(scratchLocal)
            code.i64Const(0)
            code.localGet(scratchLocal)
            code.op(WasmOpcode.i64Sub)
        }
    }

    private func emitCall(
        symbol: SymbolID?,
        callee: InternedString,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?
    ) {
        let name = ctx.interner.resolve(callee)

        if arguments.count == 1, let constant = ctx.primitiveCompanionGetterConstant(for: symbol) {
            emitExprValue(constant, for: result ?? arguments[0])
            emitCallResult(result: result, canThrow: false, thrownResult: thrownResult)
            return
        }

        if WasmRuntimeHelpers.isInlineCallee(name) {
            for argument in arguments { resolveValue(argument) }
            WasmRuntimeHelpers.emitInlineCallee(
                name: name,
                code: &code,
                ctx: ctx,
                emission: self
            )
            emitCallResult(result: result, canThrow: canThrow, thrownResult: thrownResult)
            return
        }

        let resolution = ctx.resolveCallee(
            name: name,
            symbol: symbol,
            argumentCount: arguments.count,
            argumentTypes: arguments.map { arena.exprType($0) }
        )
        for argument in arguments { resolveValue(argument) }
        switch resolution {
        case let .direct(index):
            code.call(index)
        case let .emittedHelper(index):
            code.call(index)
        case let .stub(stubName):
            code.call(ctx.stubIndex(for: stubName, argumentCount: arguments.count))
        }
        // The unsigned step helpers have a non-throwing native ABI. Their
        // Wasm implementations use the thrown global to reject invalid steps.
        let checksThrown = canThrow || name == "__kk_uint_step" || name == "__kk_ulong_step"
        emitCallResult(result: result, canThrow: checksThrown, thrownResult: thrownResult)
    }

    private func emitVirtualCall(
        receiver: KIRExprID,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        dispatch: KIRDispatchKind
    ) {
        resolveValue(receiver)
        for argument in arguments { resolveValue(argument) }

        switch dispatch {
        case let .vtable(slot):
            emitVtableIndex(receiver: receiver, slot: slot)
        case let .itable(interfaceSlot, methodSlot):
            emitItableIndex(
                receiver: receiver,
                interfaceSlot: interfaceSlot,
                methodSlot: methodSlot
            )
        case let .itableDynamic(interfaceTypeID, methodSlot):
            // `Lazy.isInitialized` / `Lazy.value` — the member bodies live in
            // the kklib and are not materializable into this module, so the
            // caller-side itable entries resolve to dead extern slots. Route
            // the interface dispatch straight to the emitted lazy helpers;
            // they implement the same field protocol on the LazyImpl layout.
            if interfaceTypeID == WasmRuntimeHelpers.stableNominalTypeID("kotlin.Lazy"),
               arguments.isEmpty, methodSlot <= 1 {
                let helper = methodSlot == 0
                    ? "kk_lazy_is_initialized" : "kk_lazy_get_value"
                code.call(ctx.emittedHelperIndex(for: helper, argumentCount: 1))
                emitCallResult(result: result, canThrow: canThrow, thrownResult: thrownResult)
                return
            }
            // Resolve the interface slot from the object's iface map. A
            // lookup miss yields table index 0 — trap rather than call
            // whatever funcref happens to live there (native's
            // kk_dispatch_error equivalent).
            resolveValue(receiver)
            code.i64Const(interfaceTypeID)
            code.i64Const(Int64(methodSlot))
            code.call(ctx.emittedHelperIndex(for: "__kk_wasm_itable_lookup", argumentCount: 3))
            code.localTee(scratchLocal)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.op(WasmOpcode.unreachable)
            code.end()
            code.localGet(scratchLocal)
            code.op(WasmOpcode.i32WrapI64)
        }

        let arity = 1 + arguments.count
        let typeIndex = ctx.module.funcTypeIndex(.i64Signature(arity))
        code.callIndirect(typeIndex)
        emitCallResult(result: result, canThrow: canThrow, thrownResult: thrownResult)
    }

    /// Pushes `vtable[slot]` of the receiver as a funcref-table index (i32).
    /// The vtable pointer lives in body slot 1 (base+8); a null vtable or an
    /// empty slot traps instead of silently calling a wrong table entry.
    private func emitVtableIndex(receiver: KIRExprID, slot: Int) {
        resolveValue(receiver)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: UInt64(WasmModuleContext.WasmLayout.vtableSlotOffset))
        code.localTee(scratchLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(scratchLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: UInt64(slot * 8))
        code.localTee(scratchLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(scratchLocal)
        code.op(WasmOpcode.i32WrapI64)
    }

    /// Pushes `itable[interfaceSlot*stride + methodSlot]` of the receiver as a
    /// funcref-table index (i32). The itable buffer pointer lives in the
    /// vtable header at `vtableItablePtrOffset`; a null vtable, missing itable
    /// buffer, or empty slot traps rather than misdispatching.
    private func emitItableIndex(receiver: KIRExprID, interfaceSlot: Int, methodSlot: Int) {
        resolveValue(receiver)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: UInt64(WasmModuleContext.WasmLayout.vtableSlotOffset))
        code.localTee(scratchLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(scratchLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i32Const(Int32(WasmModuleContext.WasmLayout.vtableItablePtrOffset))
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        code.localTee(scratchLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(scratchLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(
            offset: UInt64(
                (interfaceSlot * WasmModuleContext.WasmLayout.itableStride + methodSlot) * 8
            )
        )
        code.localTee(scratchLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(scratchLocal)
        code.op(WasmOpcode.i32WrapI64)
    }
}

