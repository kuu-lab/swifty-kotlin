@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func stringCaseAliasesChangeOnlyFirstASCIILetter() throws {
        let arena = KIRArena()
        let helpers = [
            ("decapitalize", "__kk_wasm_string_decapitalize"),
            ("capitalize", "__kk_wasm_string_capitalize"),
        ]
        var declarations = helpers.enumerated().map { index, helper in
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
        let inputs = (0..<128).map { String(UnicodeScalar($0)!) + "é😀Z" }
            + ["", "Alice", "aLICE", "A", "a", "Zebra", "zEBRA", "123", " éA"]
        for (index, text) in inputs.enumerated() {
            let value = arena.appendExpr(.unit)
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 300)),
                name: "input\(index)",
                params: [],
                body: [
                    .constValue(result: value, value: .stringLiteral(interner.intern(text))),
                    .returnValue(value),
                ]
            ))))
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
        function read(pointer) {
            const p = Number(pointer), view = new DataView(e.memory.buffer);
            const data = Number(view.getBigInt64(p, true));
            const length = Number(view.getBigInt64(p + 16, true));
            return new TextDecoder().decode(new Uint8Array(e.memory.buffer, data, length));
        }
        const inputs = Array.from({length: 128}, (_, i) => String.fromCharCode(i) + "é😀Z")
            .concat(["", "Alice", "aLICE", "A", "a", "Zebra", "zEBRA", "123", " éA"]);
        function expected(text, upper) {
            if (!text) return text;
            const c = text.charCodeAt(0);
            const mapped = upper ? (c >= 97 && c <= 122 ? c - 32 : c)
                : (c >= 65 && c <= 90 ? c + 32 : c);
            return String.fromCharCode(mapped) + text.slice(1);
        }
        for (let i = 0; i < inputs.length; ++i) {
            const text = inputs[i], pointer = e["input" + i]();
            if (read(pointer) !== text ||
                read(e.decapitalize(pointer)) !== expected(text, false) ||
                read(e.capitalize(pointer)) !== expected(text, true))
                throw Error("wrong first-letter case at " + i);
        }
        console.log(inputs.length + " first-letter cases");
        """)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "137 first-letter cases\n")
    }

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

    @Test
    func stringBlankMatchesKotlinWhitespaceForEveryChar() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func int(_ value: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(value)) }
        func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        func classify(_ value: KIRExprID, _ body: inout [KIRInstruction]) {
            let blank = call("__kk_wasm_string_is_blank", [value], &body)
            let notBlank = call("__kk_wasm_string_is_not_blank", [value], &body)
            let empty = call("__kk_wasm_string_is_empty", [value], &body)
            let notEmpty = call("__kk_wasm_string_is_not_empty", [value], &body)
            let b = call("kk_op_mul", [notBlank, int(2)], &body)
            let c = call("kk_op_mul", [empty, int(4)], &body)
            let d = call("kk_op_mul", [notEmpty, int(8)], &body)
            let x = call("kk_op_add", [blank, b], &body)
            let y = call("kk_op_add", [c, d], &body)
            let result = call("kk_op_add", [x, y], &body)
            body.append(.returnValue(result))
        }
        let parameter = KIRParameter(symbol: SymbolID(rawValue: 100), type: type)
        let code = arena.appendExpr(.symbolRef(parameter.symbol))
        var charBody: [KIRInstruction] = [.constValue(result: code, value: .symbolRef(parameter.symbol))]
        let string = call("__kk_wasm_char_to_string", [code], &charBody)
        classify(string, &charBody)
        function(1, "classifyChar", [parameter], charBody)
        let texts = [
            "", " \t\u{00A0}\u{2003}\u{2028}\u{3000}", "\u{0000} ", " ",
            "\u{0085}", "😀", "é", "\u{200B}", "\u{2029}\u{202F}", "abc", "\u{001C}\u{001F}",
        ]
        for (index, text) in texts.enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            var body: [KIRInstruction] = [.constValue(result: value, value: literal)]
            classify(value, &body)
            function(Int32(index + 2), "literal\(index)", [], body)
        }
        // Reuse the same module and input construction for all trim modes.
        var charInput: [KIRInstruction] = [.constValue(result: code, value: .symbolRef(parameter.symbol))]
        let charString = call("__kk_wasm_char_to_string", [code], &charInput)
        charInput.append(.returnValue(charString))
        function(30, "fromChar", [parameter], charInput)
        let second = KIRParameter(symbol: SymbolID(rawValue: 101), type: type)
        let lhs = arena.appendExpr(.symbolRef(parameter.symbol))
        let rhs = arena.appendExpr(.symbolRef(second.symbol))
        var appendBody: [KIRInstruction] = [
            .constValue(result: lhs, value: .symbolRef(parameter.symbol)),
            .constValue(result: rhs, value: .symbolRef(second.symbol)),
        ]
        let combined = call("__kk_string_concat_flat", [lhs, rhs], &appendBody)
        appendBody.append(.returnValue(combined))
        function(31, "concat", [parameter, second], appendBody)
        let methods = ["__kk_wasm_string_trim", "__kk_wasm_string_trim_start", "__kk_wasm_string_trim_end", "kk_string_length"]
        for (index, method) in methods.enumerated() {
            let input = arena.appendExpr(.symbolRef(parameter.symbol))
            var body: [KIRInstruction] = [.constValue(result: input, value: .symbolRef(parameter.symbol))]
            let result = call(method, [input], &body)
            body.append(.returnValue(result))
            function(Int32(index + 32), "trim" + String(index), [parameter], body)
        }
        let trimTexts = texts + [
            "\u{00A0}😀\u{202F}", "\u{0000}\u{2003}A\u{3000}\u{0000}",
            "\u{00A0}a\u{0085} ", "", "", "abc  ", "  abc", " \u{0000} ",
        ]
        for (index, text) in trimTexts.enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            function(Int32(index + 40), "trimInput" + String(index), [], [
                .constValue(result: value, value: literal), .returnValue(value),
            ])
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const module = await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e = (await WebAssembly.instantiate(module)).exports;
        // Exhaustive official Kotlin 2.4.20 Char.isWhitespace observations.
        const whitespace = new Set([9,10,11,12,13,28,29,30,31,32,160,5760,8192,8193,8194,8195,8196,8197,8198,8199,8200,8201,8202,8232,8233,8239,8287,12288]);
        for (let c = 0; c < 65536; ++c)
            assert.equal(e.classifyChar(BigInt(c)), whitespace.has(c) ? 9n : 10n, "Char " + c);
        const expected = [5n,9n,10n,9n,10n,10n,10n,10n,9n,10n,9n];
        for (let i = 0; i < expected.length; ++i)
            assert.equal(e["literal" + i](), expected[i], "literal " + i);
        function read(e, ptr) {
            const v = new DataView(e.memory.buffer), p = Number(ptr);
            const data = Number(v.getBigInt64(p, true)), len = Number(v.getBigInt64(p + 16, true));
            const b = new Uint8Array(e.memory.buffer, data, len), units = [], offsets = [];
            for (let i = 0; i < len;) {
                let cp = b[i], width = 1;
                if (cp >= 0xF0) { width = 4; cp &= 7; }
                else if (cp >= 0xE0) { width = 3; cp &= 15; }
                else if (cp >= 0xC0) { width = 2; cp &= 31; }
                for (let j = 1; j < width; j++) cp = (cp << 6) | (b[i+j] & 63);
                offsets.push(i);
                if (cp > 0xFFFF) {
                    cp -= 0x10000;
                    units.push(0xD800 + (cp >> 10), 0xDC00 + (cp & 1023));
                    offsets.push(i);
                } else units.push(cp);
                i += width;
            }
            offsets.push(len);
            return {data, len, units, offsets};
        }
        // Exhaustive all Char values: either trim removes whitespace or it
        // returns the original nonempty String. Include lone surrogates.
        for (let c = 0; c < 65536; ++c) {
            const input = e.fromChar(BigInt(c));
            for (let mode = 0; mode < 3; ++mode) {
                const result = e["trim" + mode](input);
                const got = read(e,result);
                if (whitespace.has(c)) {
                    assert.equal(got.len, 0);
                    assert.notEqual(result,input);
                    const before = read(e,input);
                    assert.equal(got.data, before.data + (mode === 2 ? 0 : before.len));
                } else {
                    assert.deepEqual(got.units,[c]);
                    assert.equal(result,input);
                }
            }
        }
        const trimExpected = [[0,0,[],true],[0,1,[],false],[0,2,[],false],[1,0,[],false],[1,1,[],false],[1,2,[],false],[2,0,[0],false],[2,1,[0,32],true],[2,2,[0],false],[3,0,[],false],[3,1,[],false],[3,2,[],false],[4,0,[133],true],[4,1,[133],true],[4,2,[133],true],[5,0,[55357,56832],true],[5,1,[55357,56832],true],[5,2,[55357,56832],true],[6,0,[233],true],[6,1,[233],true],[6,2,[233],true],[7,0,[8203],true],[7,1,[8203],true],[7,2,[8203],true],[8,0,[],false],[8,1,[],false],[8,2,[],false],[9,0,[97,98,99],true],[9,1,[97,98,99],true],[9,2,[97,98,99],true],[10,0,[],false],[10,1,[],false],[10,2,[],false],[11,0,[55357,56832],false],[11,1,[55357,56832,8239],false],[11,2,[160,55357,56832],false],[12,0,[0,8195,65,12288,0],true],[12,1,[0,8195,65,12288,0],true],[12,2,[0,8195,65,12288,0],true],[13,0,[97,133],false],[13,1,[97,133,32],false],[13,2,[160,97,133],false],[14,0,[55296],false],[14,1,[55296,8195],true],[14,2,[55296],false],[15,0,[57343],false],[15,1,[57343],false],[15,2,[8195,57343],true],[16,0,[97,98,99],false],[16,1,[97,98,99,32,32],true],[16,2,[97,98,99],false],[17,0,[97,98,99],false],[17,1,[97,98,99],false],[17,2,[32,32,97,98,99],true],[18,0,[0],false],[18,1,[0,32],false],[18,2,[32,0],false]];
        for (const [i,mode,units,identity] of trimExpected) {
            const input = i === 14 ? e.concat(e.fromChar(0xD800n),e.fromChar(0x2003n)) :
                i === 15 ? e.concat(e.fromChar(0x2003n),e.fromChar(0xDFFFn)) : e["trimInput"+i]();
            const original = read(e,input), result = e["trim"+mode](input), trimmed = read(e,result);
            assert.deepEqual(trimmed.units,units,"trim "+i+" "+mode);
            assert.equal(e.trim3(result),BigInt(units.length));
            assert.equal(result===input,identity,"trim identity "+i+" "+mode);
            let start = 0;
            if (mode !== 2) while (start < original.units.length && whitespace.has(original.units[start])) ++start;
            assert.equal(trimmed.data,original.data+original.offsets[start],"zero-copy slice "+i+" "+mode);
        }
        console.log("262212 blank and trim cases");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "262212 blank and trim cases\n")
    }

    @Test
    func charComparisonABISupportsUntypedRuntimeCallsWithoutZeroStub() throws {
        func emit(argumentCount: Int) throws -> WasmEmissionResult {
            let arena = KIRArena()
            let parameters = (0..<argumentCount).map { SymbolID(rawValue: Int32($0 + 100)) }
            let arguments = parameters.map { arena.appendExpr(.symbolRef($0)) }
            let result = arena.appendExpr(.unit)
            let instructions = zip(arguments, parameters).map {
                KIRInstruction.constValue(result: $0.0, value: .symbolRef($0.1))
            } + [
                .call(callee: interner.intern("kk_char_compareTo"), arguments: arguments,
                      result: result, canThrow: false),
                .returnValue(result),
            ]
            let decl = arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: 1), name: "compare",
                params: parameters.map { KIRParameter(symbol: $0, type: TypeID(rawValue: 0)) },
                body: instructions
            )))
            let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
            // No selected symbol or type information: this exercises the
            // runtime ABI fallback, not the statically typed inline path.
            return try WasmEmitter().emitModule(
                module: module, interner: interner, symbols: nil, types: nil,
                entrySymbol: nil, target: .wasmJS, diagnostics: nil
            )
        }
        let valid = try emit(argumentCount: 2)
        #expect(valid.stubbedCallees.isEmpty)
        #expect(try emit(argumentCount: 1).stubbedCallees == ["kk_char_compareTo"])
        #expect(try emit(argumentCount: 3).stubbedCallees == ["kk_char_compareTo"])
        guard nodePath() != nil else { return }
        let run = try runUnderNode(valid.bytes, script: """
        import fs from "node:fs";
        const { instance } = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]));
        const { compare } = instance.exports;
        const pivots = [0, 0x41, 0xD800, 0xDFFF, 0xFFFF];
        for (let i = 0; i <= 0xFFFF; i++) {
            for (const j of pivots) {
                const expected = BigInt(i < j ? -1 : i > j ? 1 : 0);
                if (compare(BigInt(i), BigInt(j)) !== expected ||
                    compare(BigInt(j), BigInt(i)) !== -expected)
                    throw new Error("incorrect Char compareTo sign");
            }
        }
        console.log(65536 * pivots.length * 2);
        """)
        let result = try #require(run)
        #expect(result.status == 0, Comment(rawValue: result.stderr))
        #expect(result.stdout == "655360\n")
    }

}
