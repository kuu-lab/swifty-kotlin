@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func charNumericBridgeMatchesNativeScalarProperties() throws {
        let arena = KIRArena()
        let type = TypeSystem().anyType
        let wrappers = [
            ("numeric", "__kk_char_numeric_value"),
            ("digit", "__kk_char_digit_value"),
        ]
        let declarations = wrappers.enumerated().map { index, pair in
            let param = KIRParameter(symbol: SymbolID(rawValue: 100), type: type)
            let arg = arena.appendExpr(.symbolRef(param.symbol))
            let result = arena.appendExpr(.unit)
            return arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 1)), name: pair.0, params: [param],
                body: [
                    .constValue(result: arg, value: .symbolRef(param.symbol)),
                    .call(
                        callee: interner.intern(pair.1), arguments: [arg],
                        result: result, canThrow: false, thrownResult: nil
                    ),
                    .returnValue(result),
                ]
            )))
        }
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }

        // Exhaustive Java numeric coverage lives in
        // javaCharacterNumericValueMatchesPinnedAllCodepoints. Keep the
        // distinct runtime digit bridge and the representative public cases.
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {});
        const e=instance.exports;
        for(const cp of [-1n,-2147483648n,2147483647n,1114112n,-9223372036854775808n,9223372036854775807n]) {
            assert.equal(e.numeric(cp),-1n,String(cp));
        }
        // Independent JDK21 Character.getNumericValue and Character.digit(cp, 36)
        // observations. Numeric now uses the pinned shared table directly;
        // the separate Kotlin radix digit bridge must still preserve its values.
        const stock=[
            [-1, -1, -1],
            [-2147483648, -1, -1],
            [2147483647, -1, -1],
            [1114112, -1, -1],
            [0, -1, -1],
            [65, 10, 10],
            [97, 10, 10],
            [90, 35, 35],
            [65313, 10, 10],
            [65370, 35, 35],
            [48, 0, 0],
            [57, 9, 9],
            [1637, 5, 5],
            [2408, 2, 2],
            [65305, 9, 9],
            [120791, 9, 9],
            [178, 2, -1],
            [179, 3, -1],
            [188, -2, -1],
            [189, -2, -1],
            [8547, 4, -1],
            [8559, 1000, -1],
            [8568, 9, -1],
            [9320, 9, -1],
            [9332, 1, -1],
            [10111, 10, -1],
            [3058, 1000, -1],
            [65799, 1, -1],
            [65834, 9000, -1],
            [66336, 1, -1],
            [68032, 1, -1],
            [119520, 0, -1],
            [128512, -1, -1],
            [55296, -1, -1],
            [57343, -1, -1],
            [1114111, -1, -1],
            [769, -1, -1],
        ];
        for(const [cp,value,digitValue] of stock){
            const digit=e.digit(BigInt(cp));
            const numeric=e.numeric(BigInt(cp));
            assert.equal(digit,BigInt(digitValue),String(cp));
            assert.equal(numeric,BigInt(value),String(cp));
            const actual=digit>=0n?digit:numeric;
            assert.equal(actual,BigInt(value),String(cp));
        }
        console.log("6 invalid inputs, "+stock.length+" numeric/digit stock cases match");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "6 invalid inputs, 37 numeric/digit stock cases match\n")
    }
}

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
    @Test
    func primitiveIdentityPreservesCarrierBitsWithoutZeroStub() throws {
        func emit(argumentCount: Int) throws -> WasmEmissionResult {
            let arena = KIRArena()
            let parameters = (0..<argumentCount).map { SymbolID(rawValue: Int32($0 + 100)) }
            let arguments = parameters.map { arena.appendExpr(.symbolRef($0)) }
            let result = arena.appendExpr(.unit)
            let instructions = zip(arguments, parameters).map {
                KIRInstruction.constValue(result: $0.0, value: .symbolRef($0.1))
            } + [
                .call(callee: interner.intern("kk_primitive_identity"), arguments: arguments,
                      result: result, canThrow: false),
                .returnValue(result),
            ]
            let decl = arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: 1), name: "identity",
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
        #expect(try emit(argumentCount: 0).stubbedCallees == ["kk_primitive_identity"])
        #expect(try emit(argumentCount: 2).stubbedCallees == ["kk_primitive_identity"])
        guard nodePath() != nil else { return }
        let run = try runUnderNode(valid.bytes, script: """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const values = [0n, 1n, -1n, 65n, 65535n, -2147483648n, 2147483647n,
            -9223372036854775808n, 9223372036854775807n, 0x7ff8000000000042n,
            BigInt.asIntN(64, 0xfff8000000000042n)];
        for (const value of values) {
            if (instance.exports.identity(value) !== value)
                throw new Error("identity altered raw carrier bits");
        }
        console.log(values.length);
        """)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "11\n")
    }

}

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


extension WasmCodegenTests {
    @Test
    func intToCharTruncatesToUTF16WithoutZeroStub() throws {
        let arena = KIRArena()
        let type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations(
            [("convert", "kk_int_to_char", 1), ("code", "kk_char_code", 1)],
            arena: arena, type: type, interner: interner,
            declarations: &declarations, buildWrapper: makeFunction
        )
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        let wasi = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmWASI, diagnostics: nil
        )
        #expect(wasi.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let script = """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        import { WASI } from "node:wasi";
        const wasi = new WASI({version: "preview1", args: [], env: {}, returnOnExit: true});
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {wasi_snapshot_preview1: wasi.wasiImport});
        const e=instance.exports;
        let hash=14695981039346656037n;
        function add(x) {
            const code=e.convert(BigInt(x));
            assert.equal(code, BigInt(x) & 65535n, String(x));
            assert.equal(e.code(code), code, "Char.code");
            hash=BigInt.asUintN(64,(hash^(code&255n))*1099511628211n);
            hash=BigInt.asUintN(64,(hash^(code>>8n))*1099511628211n);
        }
        for(let x=-65536;x<=131071;x++) add(x);
        for(const x of [-2147483648,2147483647,-2147483647,-65537,131072,0x1f600,0xd800,0xdfff,0xffff]) add(x);
        console.log(hash.toString(16));
        """
        for bytes in [emission.bytes, wasi.bytes] {
            let run = try runUnderNode(bytes, script: script)
            let result = try #require(run)
            #expect(result.status == 0, Comment(rawValue: result.stderr))
            // Pinned Kotlin 2.4.20: each Int.toChar().code, hashed as two LE bytes.
            #expect(result.stdout == "435c5686a8ed74f6\n")
        }
    }
}
