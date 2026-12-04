@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test(arguments: [false, true])
    func wasmCallResultPlansAllThrownActions(hasResultLocal: Bool) {
        let cases: [(Bool, Bool, LeanWasmCallResultPlanner.ThrownAction)] = [
            (false, false, .none),
            (false, true, .clearLocal),
            (true, true, .captureAndClearGlobal),
            (true, false, .returnZeroIfThrown),
        ]
        for (canThrow, hasThrownLocal, expectedThrown) in cases {
            let plan = LeanWasmCallResultPlanner.plan(
                hasResultLocal: hasResultLocal,
                canThrow: canThrow,
                hasThrownLocal: hasThrownLocal
            )
            #expect(plan.result == (hasResultLocal ? .store : .drop))
            #expect(plan.thrown == expectedThrown)
        }
    }

    @Test(arguments: [false, true])
    func wasmCallResultHandlesWasiStackAndThrownGlobal(capturesThrown: Bool) throws {
        let arena = KIRArena()
        let mainSymbol = SymbolID(rawValue: 1)
        let returnsValue = makeFunction(
            symbol: SymbolID(rawValue: 2),
            name: "returnsValue",
            params: [],
            body: [.returnValue(arena.appendExpr(.intLiteral(41)))]
        )
        let throwsMarker = makeFunction(
            symbol: SymbolID(rawValue: 3),
            name: "throwsMarker",
            params: [],
            body: [.rethrow(value: arena.appendExpr(.intLiteral(7)))]
        )
        let result = arena.appendExpr(.unit)
        let thrown = arena.appendExpr(.unit)
        let printer = interner.intern("__kk_println_any")
        let main = makeFunction(symbol: mainSymbol, name: "main", params: [], body: [
            .call(symbol: returnsValue.symbol, callee: returnsValue.name, arguments: [],
                  result: result, canThrow: true),
            println(printer, result),
            .call(symbol: throwsMarker.symbol, callee: throwsMarker.name, arguments: [],
                  result: nil, canThrow: true, thrownResult: capturesThrown ? thrown : nil),
            println(printer, thrown),
            .call(symbol: returnsValue.symbol, callee: returnsValue.name, arguments: [],
                  result: nil, canThrow: true),
            .call(symbol: returnsValue.symbol, callee: returnsValue.name, arguments: [],
                  result: nil, canThrow: false, thrownResult: thrown),
            println(printer, thrown),
            .returnUnit,
        ])
        let declarations = [main, returnsValue, throwsMarker].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)],
            arena: arena
        )
        let bytes = try emit(module, entry: mainSymbol)
        guard let run = try runUnderNode(bytes) else { return }
        if capturesThrown {
            #expect(run.status == 0, "\(run.stderr)")
            #expect(run.stdout == "41\n7\n0\n")
        } else {
            #expect(run.status == 70, "\(run.stderr)")
            #expect(run.stdout == "41\n")
            #expect(run.stderr.contains("Uncaught Kotlin exception:"))
        }
    }
}
