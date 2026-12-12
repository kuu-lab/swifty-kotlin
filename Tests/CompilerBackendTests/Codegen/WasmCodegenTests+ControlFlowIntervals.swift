@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func controlFlowIntervalsPlanStructuredAndNonLaminarCases() throws {
        let repeatedEdges: [KIRInstruction] = [
            .jump(7), .jump(9), .jump(7), .label(7), .label(7), .jump(9), .label(9), .jump(-1),
        ]
        #expect(try LeanWasmControlFlowPlanner.plan(repeatedEdges).map(Set.init) == Set([
            .init(label: 7, open: 0, close: 3, isLoop: false),
            .init(label: 9, open: 0, close: 6, isLoop: false),
        ]))

        let boundaryLabels: [KIRInstruction] = [
            .jump(.min), .label(.min), .label(.max), .jump(.max),
        ]
        #expect(try LeanWasmControlFlowPlanner.plan(boundaryLabels).map(Set.init) == Set([
            .init(label: .min, open: 0, close: 1, isLoop: false),
            .init(label: .max, open: 2, close: 4, isLoop: true),
        ]))

        let repeatedBackEdges: [KIRInstruction] = [.label(1), .jump(1), .nop, .jump(1)]
        #expect(try LeanWasmControlFlowPlanner.plan(repeatedBackEdges) == [
            .init(label: 1, open: 0, close: 4, isLoop: true),
        ])
        #expect(try LeanWasmControlFlowPlanner.plan([.jump(1), .label(1), .jump(1)]) == nil)
        #expect(try LeanWasmControlFlowPlanner.plan([.label(1), .label(2), .jump(1), .jump(2)]) == nil)
        #expect(try LeanWasmControlFlowPlanner.plan([.label(4)]) == [])
    }

    @Test(arguments: [false, true])
    func controlFlowEmitsStructuredOrDispatcherAndRuns(useDispatcher: Bool) throws {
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
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.heapGlobal = context.module.addGlobal(initialValue: 0, name: "heap")
        context.dataEndGlobal = context.module.addGlobal(initialValue: 0, name: "dataEnd")
        _ = context.wasmImportFDWrite()

        #expect((try LeanWasmControlFlowPlanner.plan(body) == nil) == useDispatcher)
        let bytes = try WasmFunctionEmission(ctx: context, function: function).emitBody()
        #expect(bytes.contains(WasmOpcode.brTable) == useDispatcher)

        if nodePath() != nil {
            let run = try #require(try runUnderNode(emit(module, entry: entry)))
            #expect(run.status == 0)
            #expect(run.stdout == "control flow\n")
        }
    }

    @Test
    func controlFlowUnknownTargetReportsEmissionFailure() {
        let arena = KIRArena()
        let entry = SymbolID(rawValue: 1)
        let function = makeFunction(symbol: entry, name: "missingTarget", params: [], body: [.label(0), .jump(8)])
        let decl = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let diagnostics = DiagnosticEngine()

        let error = #expect(throws: WasmEmitterError.self) {
            try WasmEmitter().emitModule(
                module: module, interner: interner, symbols: nil, types: nil, entrySymbol: entry,
                target: .wasmWASI, diagnostics: diagnostics
            )
        }
        #expect(error?.description == "wasm emitter: non-laminar control flow in 'missingTarget'")
        #expect(diagnostics.diagnostics.map(\.code) == ["KSWIFTK-WASM-0003"])
    }
}
