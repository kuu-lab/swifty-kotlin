import Foundation
import CompilerCore
import RuntimeABI

final class WasmFunctionEmission {
    let ctx: WasmModuleContext
    let function: KIRFunction
    var code = WasmCode()

    var localIndexByExpr: [Int32: Int] = [:]
    var paramLocalBySymbol: [Int32: Int] = [:]
    var scratchLocal = 0
    var nextLocal = 0

    typealias LabelInterval = LeanWasmControlFlowPlanner.Interval

    var intervals: [LabelInterval] = []
    var activeStack: [Int32] = []
    private var boxedEnumResults: Set<KIRExprID> = []

    init(ctx: WasmModuleContext, function: KIRFunction) {
        self.ctx = ctx
        self.function = function
    }

    private static let lazyTypeID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.Lazy")

    private var arena: KIRArena { ctx.kir.arena }

    func emitBody() throws -> WasmFunctionBody {
        do {
            guard let planned = try LeanWasmControlFlowPlanner.plan(function.body) else {
                throw WasmEmitterError.nonLaminarControlFlow(ctx.interner.resolve(function.name))
            }
            intervals = planned
            assignLocals()
            try emitStructuredBody()
        } catch WasmEmitterError.nonLaminarControlFlow(_) {
            intervals.removeAll()
            activeStack.removeAll()
            code = WasmCode()
            localIndexByExpr.removeAll()
            assignLocals(allowLocalReuse: false)
            // Coroutine resume dispatch can enter a loop body from outside its structured block.
            let programCounterLocal = nextLocal
            nextLocal += 1
            try emitDispatcherBody(programCounterLocal: programCounterLocal)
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
        return WasmFunctionBody(bytes: body.bytes, directCallees: body.directCallees)
    }

    private func emitStructuredBody() throws {
        var opensAt: [Int: [LabelInterval]] = [:]
        var closeCounts: [Int: Int] = [:]
        for interval in intervals {
            opensAt[interval.open, default: []].append(interval)
            closeCounts[interval.close, default: 0] += 1
        }
        for key in opensAt.keys {
            opensAt[key]?.sort { $0.close > $1.close }
        }

        for index in 0..<function.body.count {
            if let closingCount = closeCounts[index] {
                for _ in 0..<closingCount {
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

    private func emitDispatcherBody(programCounterLocal: Int) throws {
        guard !function.body.isEmpty else { return }
        let (blocks, blockByLabel) = try LeanWasmDispatcherPlanner.plan(function.body)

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

            func jump(to label: Int32, branchDepth: Int) throws {
                guard let targetBlock = blockByLabel[label] else {
                    throw WasmEmitterError.nonLaminarControlFlow(
                        ctx.interner.resolve(function.name)
                    )
                }
                code.i64Const(Int64(targetBlock))
                code.localSet(programCounterLocal)
                code.br(branchDepth)
            }

            func fallThrough() {
                if blockIndex + 1 < blocks.count {
                    code.i64Const(Int64(blockIndex + 1))
                    code.localSet(programCounterLocal)
                    code.br(dispatchDepth)
                } else {
                    code.i64Const(0)
                    code.op(WasmOpcode.return)
                }
            }

            func jumpOrFallThrough(to target: Int32) throws {
                code.openIf()
                try jump(to: target, branchDepth: dispatchDepth + 1)
                code.end()
                fallThrough()
            }

            for instructionIndex in block {
                let instruction = function.body[instructionIndex]
                guard instructionIndex == block.upperBound - 1 else {
                    try emitInstruction(instruction)
                    continue
                }

                switch instruction {
                case let .jump(target):
                    try jump(to: target, branchDepth: dispatchDepth)

                case let .jumpIfEqual(lhs, rhs, target):
                    resolveValue(lhs)
                    resolveValue(rhs)
                    code.op(WasmOpcode.i64Eq)
                    try jumpOrFallThrough(to: target)

                case let .jumpIfNotNull(value, target):
                    emitNotNullCondition(value)
                    try jumpOrFallThrough(to: target)

                case .rethrow, .returnUnit, .returnValue, .nonLocalReturn, .resumeNonLocalReturn:
                    try emitInstruction(instruction)

                default:
                    try emitInstruction(instruction)
                    fallThrough()
                }
            }
        }

        code.end()
        code.end()
        code.i64Const(0)
        code.op(WasmOpcode.return)
    }

    private func assignLocals(allowLocalReuse: Bool = true) {
        nextLocal = function.params.count
        for (index, param) in function.params.enumerated() {
            paramLocalBySymbol[param.symbol.rawValue] = index
        }

        var definitions: [(expression: Int32, position: Int)] = []
        var uses: [(expression: Int32, position: Int)] = []
        definitions.reserveCapacity(function.body.count)
        uses.reserveCapacity(function.body.count)

        func recordDef(_ id: KIRExprID, at pos: Int) {
            definitions.append((expression: id.rawValue, position: pos))
        }

        func recordUse(_ id: KIRExprID, at pos: Int) {
            uses.append((expression: id.rawValue, position: pos))
        }

        var boundaries: [Int] = []
        let arrayGet = ctx.interner.intern("kk_array_get")
        let enumArrayFactory = ctx.interner.intern("__kk_enum_make_values_array")
        let arraySize = ctx.interner.intern("kk_array_size")
        let arraySizeAlias = ctx.interner.intern("__kk_array_size")
        let enumEntryGet = ctx.interner.intern("__kk_enum_entries_get")
        var boxedEnumEntries: Set<KIRExprID> = []
        var boxedEnumArrays: Set<KIRExprID> = []
        var arrayReads: [KIRExprID: [KIRExprID]] = [:]
        var copies: [KIRExprID: [KIRExprID]] = [:]
        var safeArrayUses: [KIRExprID: Int] = [:]
        boxedEnumResults.removeAll(keepingCapacity: true)
        for (pos, instruction) in function.body.enumerated() {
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
            case let .call(symbol, callee, arguments, result, _, thrownResult, _, _):
                for arg in arguments { recordUse(arg, at: pos) }
                if let result {
                    recordDef(result, at: pos)
                    if callee == enumEntryGet, arguments.count == 2 {
                        boxedEnumEntries.insert(result)
                    } else if let receiver = arguments.first, symbol == nil, callee == arrayGet, arguments.count == 2 {
                        arrayReads[receiver, default: []].append(result)
                    } else if (symbol == nil && callee == enumArrayFactory && arguments.count == 3)
                        || (arguments.isEmpty && returnsBoxedEnumValues(symbol, callee: callee, factory: enumArrayFactory)) {
                        boxedEnumArrays.insert(result)
                    }
                }
                if let receiver = arguments.first, symbol == nil,
                   (callee == arrayGet && arguments.count == 2)
                    || ((callee == arraySize || callee == arraySizeAlias) && arguments.count == 1) {
                    safeArrayUses[receiver, default: 0] += 1
                }
                if let thrownResult { recordDef(thrownResult, at: pos) }
            case let .virtualCall(_, _, receiver, arguments, result, _, thrownResult, _):
                recordUse(receiver, at: pos)
                for arg in arguments { recordUse(arg, at: pos) }
                if let result { recordDef(result, at: pos) }
                if let thrownResult { recordDef(thrownResult, at: pos) }
            case let .copy(from, to):
                recordUse(from, at: pos)
                recordDef(to, at: pos)
                copies[from, default: []].append(to)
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
                boundaries.append(pos)
            case let .jumpIfNotNull(value, _):
                recordUse(value, at: pos)
                boundaries.append(pos)
            case .label, .jump:
                boundaries.append(pos)
            case .nop, .beginBlock, .endBlock, .returnUnit,
                 .beginNonLocalReturnScope, .endNonLocalReturnScope,
                 .beginFinallyCleanup, .endFinallyCleanup,
                 .beginFinallyGuard, .endFinallyGuard:
                break
            }
        }

        // Array<E> alone does not identify the physical element representation:
        // ordinary Array constructors can write raw ordinals. Follow the known
        // boxed-array producer only through single-definition aliases whose
        // complete use graph is read-only. Any escape, write, or phi can
        // invalidate the proof of boxed elements for the entire array.
        if !boxedEnumArrays.isEmpty || !boxedEnumEntries.isEmpty {
            let definitionCounts = Dictionary(grouping: definitions, by: \.expression).mapValues(\.count)
            let useCounts = Dictionary(grouping: uses, by: \.expression).mapValues(\.count)
            for entry in boxedEnumEntries where definitionCounts[entry.rawValue] == 1 {
                boxedEnumResults.insert(entry)
            }
            for producer in boxedEnumArrays {
                var aliases: Set<KIRExprID> = []
                var work = [producer]
                var valid = true
                while let array = work.popLast() {
                    guard aliases.insert(array).inserted else { continue }
                    let destinations = copies[array] ?? []
                    guard definitionCounts[array.rawValue] == 1,
                          useCounts[array.rawValue, default: 0] == safeArrayUses[array, default: 0] + destinations.count
                    else {
                        valid = false
                        break
                    }
                    work.append(contentsOf: destinations)
                }
                if valid {
                    for alias in aliases {
                        for value in arrayReads[alias] ?? [] where definitionCounts[value.rawValue] == 1 {
                            boxedEnumResults.insert(value)
                        }
                    }
                }
            }
        }

        // Lean extends the closed live intervals across loops/control-flow
        // boundaries and reuses dead local slots without overlapping them.
        let loopIntervals = intervals.filter(\.isLoop).map { (open: $0.open, close: $0.close) }
        let plan = requireLeanResult(planWasmLocalSlotsWithLean(
            parameterCount: function.params.count,
            bodyCount: function.body.count,
            allowReuse: allowLocalReuse,
            definitions: definitions,
            uses: uses,
            boundaries: boundaries,
            loops: loopIntervals
        ))
        localIndexByExpr = plan.localByExpression
        scratchLocal = plan.scratchLocal
        nextLocal = plan.nextLocal
    }

    private func returnsBoxedEnumValues(
        _ symbol: SymbolID?, callee: InternedString, factory: InternedString
    ) -> Bool {
        guard let symbol, let symbols = ctx.symbols, ctx.functionIndexBySymbol[symbol] != nil,
              let declaration = symbols.symbol(symbol), declaration.flags.contains(.synthetic),
              declaration.name == callee,
              let owner = symbols.parentSymbol(for: symbol), symbols.symbol(owner)?.kind == .enumClass,
              let body = arena.function(for: symbol)?.body, body.count >= 2,
              case let .returnValue(returned) = body[body.count - 1],
              case let .call(nil, runtime, arguments, result?, false, nil, _, _) = body[body.count - 2],
              runtime == factory, arguments.count == 3, result == returned
        else { return false }
        // The unlabelled return can only be reached through the preceding
        // factory call: KIR branches target labels, not arbitrary positions.
        // Bail out on any earlier explicit exit.
        return !body.dropLast().contains {
            switch $0 {
            case .returnUnit, .returnValue, .returnIfEqual, .nonLocalReturn, .resumeNonLocalReturn, .rethrow: true
            default: false
            }
        }
    }

    private func emitBoxedEnumOrdinal(_ argument: KIRExprID) {
        // Only proven boxed enum reads reach this point. Preserve either
        // null representation without touching memory.
        resolveValue(argument)
        code.localSet(scratchLocal)
        code.localGet(scratchLocal)
        code.op(WasmOpcode.i64Eqz)
        code.localGet(scratchLocal)
        code.i64Const(WasmModuleContext.WasmLayout.nullSentinel)
        code.op(WasmOpcode.i64Eq)
        code.op(WasmOpcode.i32Or)
        code.openIf(result: .i64)
        code.localGet(scratchLocal)
        code.elseBranch()
        code.localGet(scratchLocal)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: 16)
        code.end()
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

    private func isRawNullableScalar(_ value: KIRExprID) -> Bool {
        guard let types = ctx.types, let type = arena.exprType(value),
              case let .primitive(primitive, .nullable) = types.kind(of: type)
        else { return false }
        return !primitive.rawValueCollidesWithNullSentinel
    }

    private func emitNotNullCondition(_ value: KIRExprID) {
        if isRawNullableScalar(value) {
            // These concrete nullable scalar lanes carry their ordinary raw
            // values (including 0 / false), with a disjoint i64 null word.
            resolveValue(value)
            code.i64Const(WasmModuleContext.WasmLayout.nullSentinel)
            code.op(WasmOpcode.i64Ne)
            return
        }

        // Erased, boxed, nominal and platform lanes can still use either
        // null representation. Do not classify those from their low bits.
        resolveValue(value)
        code.i64Const(0)
        code.op(WasmOpcode.i64Ne)
        resolveValue(value)
        code.i64Const(WasmModuleContext.WasmLayout.nullSentinel)
        code.op(WasmOpcode.i64Ne)
        code.op(WasmOpcode.i32And)
    }

    // Only the KIR types distinguish the raw peer in T? == T from an
    // unrelated Int in an erased structural comparison.
    private func emitTypedNarrowEquality(_ arguments: [KIRExprID], negate: Bool) -> Bool {
        guard arguments.count == 2, let types = ctx.types,
              let left = arena.exprType(arguments[0]), let right = arena.exprType(arguments[1]),
              case let .primitive(lhs, lhsNullability) = types.kind(of: left),
              case let .primitive(rhs, rhsNullability) = types.kind(of: right),
              lhs == rhs, lhsNullability != rhsNullability,
              [.byte, .short, .uint, .ubyte, .ushort, .int, .boolean, .char].contains(lhs)
        else { return false }
        for arg in arguments {
            resolveValue(arg)
            code.call(ctx.emittedHelperIndex(for: "__kk_wasm_unbox_int", argumentCount: 1))
        }
        code.op(negate ? WasmOpcode.i64Ne : WasmOpcode.i64Eq)
        code.i64ExtendFromComparison()
        return true
    }

    private func rawNullableScalarComparedWithLiteralNull(
        _ lhs: KIRExprID, _ rhs: KIRExprID
    ) -> KIRExprID? {
        if arena.expr(lhs) == .null, isRawNullableScalar(rhs) { return rhs }
        if arena.expr(rhs) == .null, isRawNullableScalar(lhs) { return lhs }
        return nil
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
        if let thunk = ctx.slotThunk(for: symbol) {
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
        let external = ctx.functionIndexBySymbol.first { symbol, _ in
            ctx.symbols?.externalLinkName(for: symbol) == resolved
        }
        let declarations = external == nil ? declarationIndices(forLinkName: resolved) : []
        let helper = external == nil ? ctx.externLinkNameHelper(forLinkName: resolved) : nil
        let resolution = LeanWasmExternSymbolAddress.resolve(
            externalIndex: external?.value,
            declarationIndices: declarations,
            hasHelper: helper != nil
        )

        let slot: Int
        let trace: String
        switch resolution {
        case let .externalSymbol(index):
            guard let external else { preconditionFailure("Missing Wasm external symbol") }
            slot = ctx.module.tableSlot(forFunction: index)
            trace = "symbol \(external.key.rawValue) slot \(slot)"
        case let .declaration(index):
            slot = ctx.module.tableSlot(forFunction: index)
            trace = "decl \(index) slot \(slot)"
        case .helper:
            guard let helper else { preconditionFailure("Missing Wasm extern helper") }
            let index = ctx.emittedHelperIndex(for: helper.name, argumentCount: helper.arity)
            slot = ctx.module.tableSlot(forFunction: index)
            trace = "helper '\(helper.name)' slot \(slot)"
        case .unresolved:
            slot = 0
            trace = "0 (unresolved)"
        }
        if ProcessInfo.processInfo.environment["KSWIFTK_WASM_EXTERN_TRACE"] != nil {
            FileHandle.standardError.write(Data("extern '\(resolved)' -> \(trace)\n".utf8))
        }
        code.i64Const(Int64(slot))
    }

    private func declarationIndices(forLinkName name: String) -> [Int] {
        guard let inner = WasmModuleContext.demangleKkFnName(name) else { return [] }
        var prefixes = ["\(inner)/"]
        if !inner.hasPrefix("__"), inner.contains("__") {
            prefixes.append("\(inner.replacingOccurrences(of: "__", with: "_"))/")
        }
        return ctx.functionIndexByNameArity.compactMap { key, index in
            prefixes.contains { key.hasPrefix($0) } ? index : nil
        }
    }

    /// Convert the Swift-side private-use escape representation to canonical
    /// Wasm WTF-8; isolated Kotlin UTF-16 units remain recoverable at runtime.
    private func emitStringLiteral(_ literal: InternedString) {
        let string = ctx.interner.resolve(literal)
        let bytes = Self.wtf8Bytes(forKotlinLiteral: string)
        let offset: Int64
        if let existing = ctx.stringOffsetByLiteral[literal] {
            offset = existing
        } else {
            offset = ctx.dataOffset(for: bytes)
            ctx.stringOffsetByLiteral[literal] = offset
        }
        let cached: Int
        if let existing = ctx.stringHandleGlobalByLiteral[literal] {
            cached = existing
        } else {
            cached = ctx.module.addGlobal(initialValue: 0, name: "$__kk_literal_\(ctx.stringHandleGlobalByLiteral.count)")
            ctx.stringHandleGlobalByLiteral[literal] = cached
        }
        code.globalGet(cached)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.i64Const(offset)
        code.i64Const(Int64(bytes.count))
        code.call(ctx.emittedHelperIndex(for: "__kk_string_literal_from_utf8", argumentCount: 2))
        code.call(ctx.emittedHelperIndex(for: "__kk_string_intern", argumentCount: 1))
        code.globalSet(cached)
        code.end()
        code.globalGet(cached)
    }

    private static func wtf8Bytes(forKotlinLiteral string: String) -> [UInt8] {
        guard string.unicodeScalars.contains(where: { $0.value == 0xE800 }) else {
            return Array(string.utf8)
        }
        let units = KotlinStringSurrogateEncoding.utf16CodeUnits(string)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(string.utf8.count)
        var index = 0
        while index < units.count {
            var scalar = UInt32(units[index])
            index += 1
            if (0xD800 ... 0xDBFF).contains(scalar), index < units.count,
               (0xDC00 ... 0xDFFF).contains(units[index])
            {
                scalar = 0x10000 + ((scalar - 0xD800) << 10) + UInt32(units[index]) - 0xDC00
                index += 1
            }
            if let unicodeScalar = UnicodeScalar(scalar) {
                bytes.append(contentsOf: String(unicodeScalar).utf8)
            } else {
                // This range is exactly the isolated-surrogate case.
                bytes.append(UInt8(0xE0 | (scalar >> 12)))
                bytes.append(UInt8(0x80 | ((scalar >> 6) & 0x3F)))
                bytes.append(UInt8(0x80 | (scalar & 0x3F)))
            }
        }
        return bytes
    }

    private func emitCallResult(result: KIRExprID?, canThrow: Bool, thrownResult: KIRExprID?) {
        let resultLocal = result.flatMap { localIndexByExpr[$0.rawValue] }
        let thrownLocal = thrownResult.flatMap { localIndexByExpr[$0.rawValue] }
        let plan = LeanWasmCallResultPlanner.plan(
            hasResultLocal: resultLocal != nil,
            canThrow: canThrow,
            hasThrownLocal: thrownLocal != nil
        )
        switch plan.result {
        case .drop:
            code.op(WasmOpcode.drop)
        case .store:
            code.localSet(resultLocal!)
        }
        switch plan.thrown {
        case .none:
            break
        case .clearLocal:
            code.i64Const(0)
            code.localSet(thrownLocal!)
        case .captureAndClearGlobal:
            code.globalGet(ctx.thrownGlobal)
            code.localSet(thrownLocal!)
            code.i64Const(0)
            code.globalSet(ctx.thrownGlobal)
        case .returnZeroIfThrown:
            code.globalGet(ctx.thrownGlobal)
            code.op(WasmOpcode.i64Eqz)
            code.openIf()
            code.elseBranch()
            code.i64Const(0)
            code.op(WasmOpcode.return)
            code.end()
        }
    }

    private func storeOrDrop(_ result: KIRExprID) {
        if case let .symbolRef(symbol) = arena.expr(result),
           paramLocalBySymbol[symbol.rawValue] == nil,
           let global = ctx.globalIndexBySymbol[symbol] {
            if let local = localIndexByExpr[result.rawValue] {
                code.localTee(local)
            }
            code.globalSet(global)
        } else if let local = localIndexByExpr[result.rawValue] {
            code.localSet(local)
        } else {
            code.op(WasmOpcode.drop)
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
            emitPrimitiveOp(LeanWasmPrimitiveOps.binary(op))
            storeOrDrop(result)

        case let .unary(op, operand, result):
            resolveValue(operand)
            emitPrimitiveOp(LeanWasmPrimitiveOps.unary(op))
            storeOrDrop(result)

        case let .nullAssert(operand, result):
            resolveValue(operand)
            storeOrDrop(result)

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
            try emitVirtualCall(
                receiver: receiver,
                arguments: arguments,
                result: result,
                canThrow: canThrow,
                thrownResult: thrownResult,
                dispatch: dispatch
            )

        case let .copy(from, to):
            resolveValue(from)
            if let target = arena.exprType(to), ctx.types?.kind(of: target) == .stringStruct(.nonNull) {
                emitNominalPayload(of: from) { $0 == .stringStruct(.nonNull) }
            }
            storeOrDrop(to)

        case let .storeGlobal(value, symbol):
            resolveValue(value)
            code.globalSet(globalIndex(for: symbol))

        case let .loadGlobal(result, symbol):
            code.globalGet(globalIndex(for: symbol))
            storeOrDrop(result)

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
            if boxedEnumResults.contains(value),
               let types = ctx.types, let symbols = ctx.symbols,
               case let .classType(owner) = types.kind(of: symbols.functionSignature(for: function.symbol)?.returnType ?? function.returnType),
               owner.nullability == .nonNull, symbols.symbol(owner.classSymbol)?.kind == .enumClass {
                emitBoxedEnumOrdinal(value)
            } else {
                resolveValue(value)
            }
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
            emitNotNullCondition(value)
            code.brIf(try branchDepth(to: target))
        }
    }

    private func globalIndex(for symbol: SymbolID) -> Int {
        if let existing = ctx.globalIndexBySymbol[symbol] { return existing }
        let index = ctx.module.addGlobal(initialValue: 0, name: "$g\(symbol.rawValue)")
        ctx.globalIndexBySymbol[symbol] = index
        return index
    }

    private func emitPrimitiveOp(_ plan: LeanWasmPrimitiveOps.Plan) {
        switch plan {
        case .opcode(let opcode):
            code.op(opcode)
        case .comparison(let opcode):
            code.op(opcode)
            code.i64ExtendFromComparison()
        case .identity:
            break
        case .negate(let opcode):
            code.localSet(scratchLocal)
            code.i64Const(0)
            code.localGet(scratchLocal)
            code.op(opcode)
        }
    }

    /// The Char ABI also has callers routed from Comparable and boxed
    /// values. Only the resolved Char extension with concrete non-null
    /// scalar operands can use the unsigned code-unit comparison directly.
    private func emitStaticallyTypedCharCompare(
        symbol: SymbolID?, arguments: [KIRExprID], result: KIRExprID?
    ) -> Bool {
        guard arguments.count == 2, let symbol, let result,
              let types = ctx.types, let symbols = ctx.symbols,
              let declaration = symbols.symbol(symbol), declaration.kind == .function,
              declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "text", "compareTo"],
              symbols.externalLinkNameIfKnown(for: symbol) == "kk_char_compareTo",
              let signature = symbols.functionSignature(for: symbol),
              signature.receiverType == types.charType,
              signature.parameterTypes == [types.charType], signature.returnType == types.intType,
              arena.exprType(arguments[0]) == types.charType,
              arena.exprType(arguments[1]) == types.charType,
              arena.exprType(result) == types.intType
        else { return false }

        func emitCodeUnit(_ operand: KIRExprID) {
            resolveValue(operand)
            code.i64Const(0xFFFF)
            code.op(WasmOpcode.i64And)
        }
        emitThreeWayCompare(lessThan: WasmOpcode.i64LtU, greaterThan: WasmOpcode.i64GtU) {
            emitCodeUnit(arguments[0])
            emitCodeUnit(arguments[1])
        }
        return true
    }

    /// Inline only compiler-generated comparisons of concrete non-null
    /// scalar values whose KIR type agrees with the constant ABI kind.
    /// The general primitive runtime entry also has boxed callers; leave
    /// their existing resolution untouched instead of treating them as raw.
    private func emitStaticallyTypedPrimitiveCompare(_ arguments: [KIRExprID]) -> Bool {
        guard arguments.count == 3, let types = ctx.types,
              let lhsType = arena.exprType(arguments[0]),
              let rhsType = arena.exprType(arguments[1]),
              let kindType = arena.exprType(arguments[2]),
              case .primitive(.int, .nonNull) = types.kind(of: kindType),
              case let .primitive(lhs, .nonNull) = types.kind(of: lhsType),
              case let .primitive(rhs, .nonNull) = types.kind(of: rhsType),
              case let .intLiteral(kind) = arena.expr(arguments[2])
        else { return false }

        // Integer compareTo overloads select the signed widest ABI kind.
        // Both operands are independently normalized to their declared width.
        func signedInteger(_ type: PrimitiveType) -> Bool {
            switch type {
            case .byte, .short, .int, .long: true
            default: false
            }
        }
        func unsignedInteger(_ type: PrimitiveType) -> Bool {
            switch type {
            case .ubyte, .ushort, .uint, .ulong: true
            default: false
            }
        }
        let signed = signedInteger(lhs) && signedInteger(rhs)
        let unsigned = unsignedInteger(lhs) && unsignedInteger(rhs)
        if signed {
            guard kind == (lhs == .long || rhs == .long ? 1 : 0) else { return false }
        } else if unsigned {
            let expectedKind: Int64
            if lhs == .ulong || rhs == .ulong {
                expectedKind = 3
            } else if lhs == .uint || rhs == .uint {
                expectedKind = 2
            } else {
                expectedKind = 0
            }
            guard kind == expectedKind else { return false }
        } else {
            guard lhs == rhs else { return false }
            switch (lhs, kind) {
            case (.boolean, 4), (.float, 6), (.double, 7):
                break
            default:
                return false
            }
        }

        func emitKey(_ expression: KIRExprID, type: PrimitiveType) {
            resolveValue(expression)
            switch type {
            case .byte, .short:
                // Restore the signed storage width before comparing as i64.
                let shift: Int64 = type == .byte ? 56 : 48
                code.i64Const(shift)
                code.op(WasmOpcode.i64Shl)
                code.i64Const(shift)
                code.op(WasmOpcode.i64ShrS)
            case .ubyte, .ushort:
                code.i64Const(type == .ubyte ? 0xFF : 0xFFFF)
                code.op(WasmOpcode.i64And)
            case .int:
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.i64ExtendI32S)
            case .uint:
                code.op(WasmOpcode.i32WrapI64)
                code.op(WasmOpcode.i64ExtendI32U)
            case .float, .double:
                emitFloatingCompareKey(isFloat: type == .float)
            default:
                break
            }
        }
        emitThreeWayCompare(
            lessThan: signed ? WasmOpcode.i64LtS : WasmOpcode.i64LtU,
            greaterThan: signed ? WasmOpcode.i64GtS : WasmOpcode.i64GtU
        ) {
            emitKey(arguments[0], type: lhs)
            emitKey(arguments[1], type: rhs)
        }
        return true
    }

    private func emitThreeWayCompare(lessThan: UInt8, greaterThan: UInt8, pushOperands: () -> Void) {
        pushOperands()
        code.op(lessThan)
        code.openIf(result: .i64)
        code.i64Const(-1)
        code.elseBranch()
        pushOperands()
        code.op(greaterThan)
        code.op(WasmOpcode.i64ExtendI32U)
        code.end()
    }

    /// Map canonical IEEE floating encodings to an unsigned total-order
    /// key: negatives reversed, -0 before +0, and all NaNs after infinity.
    private func emitFloatingCompareKey(isFloat: Bool) {
        let sign: Int64 = isFloat ? 0x8000_0000 : Int64.min
        let magnitude: Int64 = isFloat ? 0x7FFF_FFFF : Int64.max
        let mask: Int64 = isFloat ? 0xFFFF_FFFF : -1
        let infinity: Int64 = isFloat ? 0x7F80_0000 : 0x7FF0_0000_0000_0000
        let canonicalNaN: Int64 = isFloat ? 0x7FC0_0000 : 0x7FF8_0000_0000_0000
        code.i64Const(mask)
        code.op(WasmOpcode.i64And)
        code.localTee(scratchLocal)
        code.i64Const(magnitude)
        code.op(WasmOpcode.i64And)
        code.i64Const(infinity)
        code.op(WasmOpcode.i64GtU)
        code.openIf()
        code.i64Const(canonicalNaN)
        code.localSet(scratchLocal)
        code.end()
        code.localGet(scratchLocal)
        code.i64Const(sign)
        code.op(WasmOpcode.i64And)
        code.op(WasmOpcode.i64Eqz)
        code.openIf(result: .i64)
        code.localGet(scratchLocal)
        code.i64Const(sign)
        code.op(WasmOpcode.i64Or)
        code.elseBranch()
        code.localGet(scratchLocal)
        code.i64Const(mask)
        code.op(WasmOpcode.i64Xor)
        code.end()
    }

    private func emitNominalPayload(of value: KIRExprID, matching matches: (TypeKind) -> Bool) {
        guard let types = ctx.types, let symbols = ctx.symbols, let type = arena.exprType(value),
              case let .classType(owner) = types.kind(of: type), owner.nullability == .nonNull,
              let declaration = symbols.symbol(owner.classSymbol), declaration.flags.contains(.valueType),
              !declaration.fqName.isEmpty,
              let declared = symbols.effectiveValueClassUnderlyingType(for: owner.classSymbol)
        else { return }
        let payload = types.substituteNominalTypeParameters(in: declared, owner: owner.classSymbol, ownerArgs: owner.args)
        guard matches(types.kind(of: payload)) else { return }
        let name = declaration.fqName.map(ctx.interner.resolve).joined(separator: ".")
        code.i64Const(WasmRuntimeHelpers.stableNominalTypeID(name))
        code.call(ctx.emittedHelperIndex(for: "kk_value_class_unbox", argumentCount: 2))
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

        if name == "kk_char_compareTo", !canThrow, thrownResult == nil,
           emitStaticallyTypedCharCompare(symbol: symbol, arguments: arguments, result: result)
        {
            emitCallResult(result: result, canThrow: false, thrownResult: nil)
            return
        }

        if name == "kk_primitive_compareTo", symbol == nil, !canThrow, thrownResult == nil,
           emitStaticallyTypedPrimitiveCompare(arguments)
        {
            emitCallResult(result: result, canThrow: false, thrownResult: nil)
            return
        }

        // Like Native, keep the unspecialized reified template valid and
        // non-executable. Concrete consumers expand the marker in KIR.
        // The retained enumValues symbol names the Kotlin declaration, not
        // a Wasm callable with the hidden-token-only marker signature.
        if name == "$reifiedEnumValues", let symbol,
           ctx.symbols?.symbol(symbol)?.fqName == KnownCompilerNames(interner: ctx.interner).kotlinEnumValuesFQName {
            code.op(WasmOpcode.unreachable)
            return
        }

        if arguments.count == 1, let constant = ctx.primitiveCompanionGetterConstant(for: symbol) {
            emitExprValue(constant, for: result ?? arguments[0])
            emitCallResult(result: result, canThrow: false, thrownResult: thrownResult)
            return
        }

        if symbol == nil, !canThrow, thrownResult == nil,
           (name == "kk_structural_eq" || name == "kk_structural_ne"),
           arguments.count == 2,
           let nullableScalar = rawNullableScalarComparedWithLiteralNull(arguments[0], arguments[1])
        {
            // Structural equality canonicalizes null to a reference zero.
            // This concrete scalar slot instead uses a disjoint null word.
            emitNotNullCondition(nullableScalar)
            if name == "kk_structural_eq" { code.op(WasmOpcode.i32Eqz) }
            code.i64ExtendFromComparison()
            emitCallResult(result: result, canThrow: false, thrownResult: nil)
            return
        }

        if symbol == nil, !canThrow, thrownResult == nil,
           (name == "kk_structural_eq" || name == "kk_structural_ne"),
           emitTypedNarrowEquality(arguments, negate: name == "kk_structural_ne")
        {
            emitCallResult(result: result, canThrow: false, thrownResult: nil)
            return
        }

        if symbol == nil, (name == "kk_unbox_int" || name == "kk_unbox_int_static"),
           arguments.count == 1, boxedEnumResults.contains(arguments[0]) {
            emitBoxedEnumOrdinal(arguments[0])
            emitCallResult(result: result, canThrow: canThrow, thrownResult: thrownResult)
            return
        }

        let boxUnboxClassification = WasmRuntimeHelpers.boxUnboxClassificationIfCandidate(for: name)
        if WasmRuntimeHelpers.isInlineCallee(name, boxUnboxClassification: boxUnboxClassification),
           ctx.selectedOrdinarySourceFunctionIndex(symbol: symbol, callee: callee) == nil {
            for argument in arguments { resolveValue(argument) }
            if boxUnboxClassification?.family == .unbox, arguments.count == 1, let result,
               let source = arena.exprType(arguments[0]), let types = ctx.types {
                switch types.kind(of: source) {
                case .any, .typeParam, .intersection:
                    emitNominalPayload(of: result) {
                        if case .primitive(_, .nonNull) = $0 { return true }
                        return false
                    }
                default: break
                }
            }
            WasmRuntimeHelpers.emitInlineCallee(
                name: name,
                code: &code,
                ctx: ctx,
                emission: self,
                boxUnboxClassification: boxUnboxClassification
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
        case let .direct(index), let .emittedHelper(index):
            code.call(index)
        case let .stub(stubName):
            code.call(ctx.stubIndex(for: stubName, argumentCount: arguments.count))
        }
        // The unsigned step helpers have a non-throwing native ABI. Their
        // Wasm implementations use the thrown global to reject invalid steps.
        var checksThrown = canThrow || name == "__kk_uint_step" || name == "__kk_ulong_step"
        if case .emittedHelper = resolution, name == "kk_any_hashCode" || name == "kk_any_member_hashCode" {
            checksThrown = true
        }
        emitCallResult(result: result, canThrow: checksThrown, thrownResult: thrownResult)
    }

    private func emitVirtualCall(
        receiver: KIRExprID,
        arguments: [KIRExprID],
        result: KIRExprID?,
        canThrow: Bool,
        thrownResult: KIRExprID?,
        dispatch: KIRDispatchKind
    ) throws {
        guard let plan = LeanWasmVirtualCallPlanner.plan(
            dispatch, argumentCount: arguments.count, lazyTypeID: Self.lazyTypeID
        ) else {
            throw WasmEmitterError.leanVirtualCallPlanUnavailable(ctx.interner.resolve(function.name))
        }
        resolveValue(receiver)
        for argument in arguments { resolveValue(argument) }

        switch plan {
        case let .vtable(slot):
            emitVtableIndex(receiver: receiver, slot: slot)
        case let .fixedItable(interfaceSlot, methodSlot):
            emitItableIndex(
                receiver: receiver,
                interfaceSlot: interfaceSlot,
                methodSlot: methodSlot
            )
        case let .lazyHelper(helper):
            // The kklib member bodies are unavailable here, leaving dead extern slots in the caller's itable.
            code.call(ctx.emittedHelperIndex(for: helper, argumentCount: 1))
            emitCallResult(result: result, canThrow: canThrow, thrownResult: thrownResult)
            return
        case let .dynamicItable(interfaceTypeID, methodSlot):
            // Resolve the interface slot from the object's iface map. A
            // lookup miss yields table index 0 — trap rather than call
            // whatever funcref happens to live there (native's
            // kk_dispatch_error equivalent).
            resolveValue(receiver)
            code.i64Const(interfaceTypeID)
            code.i64Const(Int64(methodSlot))
            code.call(ctx.emittedHelperIndex(for: "__kk_wasm_itable_lookup", argumentCount: 3))
            trapIfZeroThenWrapToI32()
        }

        let arity = 1 + arguments.count
        let typeIndex = ctx.module.funcTypeIndex(.i64Signature(arity))
        code.callIndirect(typeIndex)
        emitCallResult(result: result, canThrow: canThrow, thrownResult: thrownResult)
    }

    private func trapIfZeroThenWrapToI32() {
        code.localTee(scratchLocal)
        code.op(WasmOpcode.i64Eqz)
        code.openIf()
        code.op(WasmOpcode.unreachable)
        code.end()
        code.localGet(scratchLocal)
        code.op(WasmOpcode.i32WrapI64)
    }

    private func pushVtablePointer(_ receiver: KIRExprID) {
        resolveValue(receiver)
        code.op(WasmOpcode.i32WrapI64)
        code.i64Load(offset: UInt64(WasmModuleContext.WasmLayout.vtableSlotOffset))
        trapIfZeroThenWrapToI32()
    }

    /// Pushes `vtable[slot]` of the receiver as a funcref-table index (i32).
    /// The vtable pointer lives in body slot 1 (base+8); a null vtable or an
    /// empty slot traps instead of silently calling a wrong table entry.
    private func emitVtableIndex(receiver: KIRExprID, slot: Int) {
        pushVtablePointer(receiver)
        code.i64Load(offset: UInt64(slot * 8))
        trapIfZeroThenWrapToI32()
    }

    /// Pushes `itable[interfaceSlot*stride + methodSlot]` of the receiver as a
    /// funcref-table index (i32). The itable buffer pointer lives in the
    /// vtable header at `vtableItablePtrOffset`; a null vtable, missing itable
    /// buffer, or empty slot traps rather than misdispatching.
    private func emitItableIndex(receiver: KIRExprID, interfaceSlot: Int, methodSlot: Int) {
        pushVtablePointer(receiver)
        code.i32Const(Int32(WasmModuleContext.WasmLayout.vtableItablePtrOffset))
        code.op(WasmOpcode.i32Add)
        code.i64Load(offset: 0)
        trapIfZeroThenWrapToI32()
        code.i64Load(
            offset: UInt64(
                (interfaceSlot * WasmModuleContext.WasmLayout.itableStride + methodSlot) * 8
            )
        )
        trapIfZeroThenWrapToI32()
    }
}

