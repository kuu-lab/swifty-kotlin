@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func charToDoubleConvertsCodeUnitWithoutZeroStub() throws {
        func emit(argumentCount: Int) throws -> WasmEmissionResult {
            let arena = KIRArena()
            let parameters = (0..<argumentCount).map { SymbolID(rawValue: Int32($0 + 100)) }
            let arguments = parameters.map { arena.appendExpr(.symbolRef($0)) }
            let result = arena.appendExpr(.unit)
            let instructions = zip(arguments, parameters).map {
                KIRInstruction.constValue(result: $0.0, value: .symbolRef($0.1))
            } + [
                .call(callee: interner.intern("kk_char_toDouble"), arguments: arguments,
                      result: result, canThrow: false),
                .returnValue(result),
            ]
            let decl = arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: 1),
                name: "convertChar",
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
        #expect(try emit(argumentCount: 0).stubbedCallees == ["kk_char_toDouble"])
        #expect(try emit(argumentCount: 2).stubbedCallees == ["kk_char_toDouble"])
        guard nodePath() != nil else { return }
        let run = try runUnderNode(valid.bytes, script: """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const bits = new DataView(new ArrayBuffer(8));
        // Check the whole Char domain, including isolated UTF-16 surrogates.
        for (let code = 0; code <= 0xffff; code++) {
            bits.setFloat64(0, code, true);
            if (instance.exports.convertChar(BigInt(code)) !== bits.getBigInt64(0, true))
                throw new Error(`incorrect code unit ${code}`);
        }
        console.log("65536 code units");
        """)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "65536 code units\n")
    }
}
