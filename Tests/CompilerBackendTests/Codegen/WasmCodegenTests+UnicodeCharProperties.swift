@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func charCaseAliasesPreserveLowerAndUpperDirection() throws {
        let arena = KIRArena()
        let helpers = [
            ("lowerCode", "__kk_wasm_char_lower"),
            ("lowerString", "__kk_wasm_char_lower_str"),
            ("nativeLowerCode", "__kk_char_lowercase_code"),
            ("nativeLowerString", "__kk_char_lowercase_string"),
            ("upperCode", "__kk_wasm_char_upper"),
            ("upperString", "__kk_wasm_char_upper_str"),
        ]
        let declarations = helpers.enumerated().map { index, helper in
            let parameter = SymbolID(rawValue: Int32(index + 100))
            let input = arena.appendExpr(.symbolRef(parameter))
            let result = arena.appendExpr(.unit)
            return arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 1)),
                name: helper.0,
                params: [KIRParameter(symbol: parameter, type: TypeID(rawValue: 0))],
                body: [
                    .constValue(result: input, value: .symbolRef(parameter)),
                    .call(callee: interner.intern(helper.1), arguments: [input],
                          result: result, canThrow: false),
                    .returnValue(result),
                ]
            )))
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const e = instance.exports;
        function readString(pointer) {
            const p = Number(pointer);
            const view = new DataView(e.memory.buffer);
            const data = Number(view.getBigInt64(p, true));
            const length = Number(view.getBigInt64(p + 16, true));
            return new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length));
        }
        for (let i = 0; i < 128; ++i) {
            const code = BigInt(i);
            const text = String.fromCharCode(i);
            const lower = text.toLowerCase(), upper = text.toUpperCase();
            if (e.lowerCode(code) !== BigInt(lower.charCodeAt(0)) ||
                readString(e.lowerString(code)) !== lower ||
                e.nativeLowerCode(code) !== BigInt(lower.charCodeAt(0)) ||
                readString(e.nativeLowerString(code)) !== lower ||
                e.upperCode(code) !== BigInt(upper.charCodeAt(0)) ||
                readString(e.upperString(code)) !== upper)
                throw Error("wrong ASCII case at " + i);
        }
        console.log("128 ASCII code units");
        """)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "128 ASCII code units\n")
    }

    @Test
    func unicodeCharPropertiesRetainCategoriesAndDerivedCaseFlags() throws {
        let arena = KIRArena()
        let helpers = [
            ("category", "__kk_char_unicode_category"),
            ("upper", "__kk_char_is_uppercase"),
            ("lower", "__kk_char_is_lowercase"),
        ]
        let declarations = helpers.enumerated().map { index, helper in
            let parameter = SymbolID(rawValue: Int32(index + 100))
            let input = arena.appendExpr(.symbolRef(parameter))
            let result = arena.appendExpr(.unit)
            return arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 1)),
                name: helper.0,
                params: [KIRParameter(symbol: parameter, type: TypeID(rawValue: 0))],
                body: [
                    .constValue(result: input, value: .symbolRef(parameter)),
                    .call(callee: interner.intern(helper.1), arguments: [input],
                          result: result, canThrow: false),
                    .returnValue(result),
                ]
            )))
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let diagnostics = DiagnosticEngine()
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: diagnostics
        )
        #expect(!diagnostics.hasError)
        #expect(emission.stubbedCallees.isEmpty)
        // One compact shared table rather than a separate table per helper.
        #expect(emission.bytes.count < 160_000)
        guard nodePath() != nil else { return }

        let run = try runUnderNode(emission.bytes, script: """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const { category, upper, lower } = instance.exports;
        for (const c of [0, 9, 32, 48, 65, 97, 223, 688, 769, 453, 1633, 8544, 8560,
                         9398, 9424, 8205, 8232, 19968, 55295, 55296, 57343, 57344, 65535,
                         0x10400, 0x10428, -1, 0x110000]) {
            const code = BigInt(c);
            console.log(`${c}:${category(code)}:${upper(code)}:${lower(code)}`);
        }
        """)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == """
        0:15:0:0
        9:15:0:0
        32:12:0:0
        48:9:0:0
        65:1:1:0
        97:2:0:1
        223:2:0:1
        688:4:0:1
        769:6:0:0
        453:3:0:0
        1633:9:0:0
        8544:10:1:0
        8560:10:0:1
        9398:27:1:0
        9424:27:0:1
        8205:16:0:0
        8232:13:0:0
        19968:5:0:0
        55295:0:0:0
        55296:18:0:0
        57343:18:0:0
        57344:17:0:0
        65535:0:0:0
        66560:1:1:0
        66600:2:0:1
        -1:0:0:0
        1114112:0:0:0

        """)
    }
}
