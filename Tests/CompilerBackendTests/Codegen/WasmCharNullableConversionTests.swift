@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func nullableCharDecimalConversionRejectsRadixLettersAndNonDigits() throws {
        func emit(argumentCount: Int) throws -> WasmEmissionResult {
            let arena = KIRArena()
            let parameters = (0..<argumentCount).map { SymbolID(rawValue: Int32($0 + 100)) }
            let arguments = parameters.map { arena.appendExpr(.symbolRef($0)) }
            let result = arena.appendExpr(.unit)
            let instructions = zip(arguments, parameters).map {
                KIRInstruction.constValue(result: $0.0, value: .symbolRef($0.1))
            } + [
                .call(callee: interner.intern("kk_char_toIntOrNull"), arguments: arguments,
                      result: result, canThrow: false),
                .returnValue(result),
            ]
            let decl = arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: 1), name: "convertDecimal",
                params: parameters.map { KIRParameter(symbol: $0, type: TypeID(rawValue: 0)) },
                body: instructions
            )))
            let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
            return try WasmEmitter().emitModule(
                module: module, interner: interner, symbols: nil, types: nil,
                entrySymbol: nil, target: .wasmJS, diagnostics: nil
            )
        }

        let valid = try emit(argumentCount: 1)
        #expect(valid.stubbedCallees.isEmpty)
        #expect(try emit(argumentCount: 0).stubbedCallees == ["kk_char_toIntOrNull"])
        #expect(try emit(argumentCount: 2).stubbedCallees == ["kk_char_toIntOrNull"])
        guard nodePath() != nil else { return }

        let run = try runUnderNode(valid.bytes, script: """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const f = instance.exports.convertDecimal;
        const nil = -(1n << 63n);
        for (const [code, expected] of [
          [0, nil], [48, 0n], [57, 9n], [65, nil], [122, nil],
          [0x0665, 5n], [0x0968, 2n], [0xff19, 9n], [0xff21, nil],
          [0x00b2, nil], [0x2163, nil], [0xd800, nil], [0xffff, nil],
        ]) {
          if (f(BigInt(code)) !== expected) throw new Error(`wrong decimal result for ${code}`);
        }
        console.log("decimal conversion OK");
        """)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "decimal conversion OK\n")
    }
}
