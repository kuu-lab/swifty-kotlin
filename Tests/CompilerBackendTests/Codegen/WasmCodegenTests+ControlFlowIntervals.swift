@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func controlFlowIntervalsMatchLegacySwift() throws {
        let labels: [Int32] = [.min, 0, .max]
        let instructions = labels.map(KIRInstruction.label) + labels.map(KIRInstruction.jump)
        // Exhaust the instruction orders for three one-edge labels, including crossing loops.
        for body in permutations(instructions) {
            let actual = try LeanWasmControlFlowPlanner.plan(body).map(Set.init)
            #expect(actual == legacyWasmIntervals(body).map(Set.init))
        }

        let repeatedEdges: [KIRInstruction] = [
            .jump(7), .jump(9), .jump(7), .label(7), .label(7), .jump(9), .label(9), .jump(-1),
        ]
        let repeatedPlan = try LeanWasmControlFlowPlanner.plan(repeatedEdges).map(Set.init)
        #expect(repeatedPlan == legacyWasmIntervals(repeatedEdges).map(Set.init))

        let repeatedBackEdges: [KIRInstruction] = [.label(1), .jump(1), .nop, .jump(1)]
        #expect(try LeanWasmControlFlowPlanner.plan(repeatedBackEdges) == [
            .init(label: 1, open: 0, close: 4, isLoop: true),
        ])
        #expect(try LeanWasmControlFlowPlanner.plan([.jump(1), .label(1), .jump(1)]) == nil)
        #expect(try LeanWasmControlFlowPlanner.plan([.label(4)]) == [])
    }

    @Test(arguments: [false, true])
    func controlFlowEmitsLegacyBytesAndRuns(useDispatcher: Bool) throws {
        let arena = KIRArena()
        let zero = arena.appendExpr(.unit)
        let one = arena.appendExpr(.unit)
        let output = arena.appendExpr(.unit)
        let loop: Int32 = -42
        let entry = SymbolID(rawValue: 1)
        let branch = KIRInstruction.jumpIfEqual(lhs: zero, rhs: one, target: loop)
        var body: [KIRInstruction] = [
            .constValue(result: zero, value: .intLiteral(0)),
            .constValue(result: one, value: .intLiteral(1)),
        ]
        if useDispatcher { body.append(.jumpIfNotNull(value: one, target: loop)) }
        body += [
            .label(loop),
            branch,
            .constValue(result: output, value: .stringLiteral(interner.intern("control flow"))),
            println(interner.intern("__kk_println_raw"), output),
            .returnUnit,
        ]
        let function = makeFunction(symbol: entry, name: "main", params: [], body: body)
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        func makeEmission() -> WasmFunctionEmission {
            let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
            context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
            context.dataEndGlobal = context.module.addGlobal(initialValue: 0, name: "dataEnd")
            _ = context.wasmImportFDWrite()
            return WasmFunctionEmission(ctx: context, function: function)
        }

        #expect((try LeanWasmControlFlowPlanner.plan(body) == nil) == useDispatcher)
        let leanBytes = try makeEmission().emitBody()
        let legacyBytes = try makeEmission().emitBody(using: legacyWasmIntervals)
        #expect(leanBytes == legacyBytes)
        #expect(leanBytes.contains(WasmOpcode.brTable) == useDispatcher)

        if nodePath() != nil {
            let run = try #require(try runUnderNode(emit(module, entry: entry)))
            #expect(run.status == 0)
            #expect(run.stdout == "control flow\n")
        }
    }

    @Test
    func controlFlowUnknownTargetKeepsLegacyFailure() {
        let arena = KIRArena()
        let entry = SymbolID(rawValue: 1)
        let function = makeFunction(symbol: entry, name: "missingTarget", params: [], body: [.label(0), .jump(8)])
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        func makeEmission() -> WasmFunctionEmission {
            let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
            return WasmFunctionEmission(ctx: context, function: function)
        }

        let legacyError = #expect(throws: WasmEmitterError.self) {
            try makeEmission().emitBody(using: legacyWasmIntervals)
        }
        let diagnostics = DiagnosticEngine()
        let error = #expect(throws: WasmEmitterError.self) {
            try WasmEmitter().emitModule(
                module: module, interner: interner, symbols: nil, types: nil, entrySymbol: entry,
                target: .wasmWASI, diagnostics: diagnostics
            )
        }
        #expect(error?.description == legacyError?.description)
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-WASM-0003"])
    }

    private func permutations<T>(_ values: [T]) -> [[T]] {
        if values.isEmpty { return [[]] }
        return values.indices.flatMap { index in
            var remaining = values
            let first = remaining.remove(at: index)
            return permutations(remaining).map { [first] + $0 }
        }
    }

    // The pre-migration Swift planner, retained as a differential oracle.
    private func legacyWasmIntervals(_ body: [KIRInstruction]) -> [WasmFunctionEmission.LabelInterval]? {
        typealias LabelInterval = WasmFunctionEmission.LabelInterval
        var intervals: [LabelInterval] = []
        var labelPositions: [Int32: Int] = [:]
        var branches: [(pos: Int, target: Int32)] = []
        for (index, instruction) in body.enumerated() {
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
                return nil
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
                return nil
            }
            stack.append(interval)
        }
        return intervals
    }
}
