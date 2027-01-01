import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test
    func checkedStringGetUsesSignedIndexAndLogicalUTF16Length() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let error = SymbolID(rawValue: 80)
        var fixture = WasmRuntimeKIRFixture(
            arena: arena, type: type, interner: interner,
            initialDeclarations: [arena.appendDecl(.global(KIRGlobal(symbol: error, type: type)))],
            buildWrapper: makeFunction
        )
        let wrappers = [
            ("get", "kk_string_get", 2, true),
            ("flat", "__kk_string_get_flat", 2, true),
            ("slice", "__kk_wasm_string_substring_to", 3, true),
            ("unit", "__kk_wasm_char_to_string", 1, false),
            ("message", "__kk_throwable_message", 1, false),
            ("isType", "kk_op_is", 2, false),
        ]
        for (index, (name, callee, arity, canThrow)) in wrappers.enumerated() {
            let parameters = fixture.param(arity)
            let arguments = parameters.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(arguments, parameters).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let thrown = canThrow ? arena.appendExpr(.unit) : nil
            let result = fixture.call(callee, arguments, &body, thrown: thrown)
            if let thrown { body.append(.storeGlobal(value: thrown, symbol: error)) }
            body.append(.returnValue(result))
            fixture.function(Int32(index + 1), name, parameters, body)
        }
        let last = arena.appendExpr(.unit)
        fixture.function(10, "error", [], [.loadGlobal(result: last, symbol: error), .returnValue(last)])
        for (index, text) in ["", "abc", "a𝄞z"].enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text))
            let value = arena.appendExpr(literal)
            fixture.function(Int32(index + 20), "text\(index)", [], [
                .constValue(result: value, value: literal), .returnValue(value),
            ])
        }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let typeID = StableFNV1a64.digest("java.lang.StringIndexOutOfBoundsException") & ((1 << 55) - 1)
        let run = try #require(try runUnderNode(emission.bytes, script: """
        import fs from 'node:fs';
        import assert from 'node:assert/strict';
        const e = (await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {})).instance.exports;
        const load = (s, off) => new DataView(e.memory.buffer).getBigInt64(Number(s) + off, true);
        function failure(actual, expected) {
            assert.equal(actual, 0n);
            const error = e.error();
            assert.equal(e.isType(error, (\(typeID)n << 9n) | 6n), 1n);
            const message = e.message(error);
            const raw = new Uint8Array(e.memory.buffer, Number(load(message, 0)), Number(load(message, 16)));
            assert.equal(new TextDecoder().decode(raw), expected);
        }
        for (const read of [e.get, e.flat]) {
            for (const [s, expected, cache] of [
                [e.text0(), [], 1n], [e.text1(), [97,98,99], 4n],
                [e.text2(), [97,55348,56606,122], -5n], [e.unit(55296n), [55296], -2n]
            ]) {
                for (const i of [-2147483648, -1, expected.length, 2147483647]) {
                    failure(read(s, BigInt(i)), 'Index ' + i + ' out of bounds for length ' + expected.length);
                }
                expected.forEach((unit, i) => {
                    assert.equal(read(s, BigInt(i)), BigInt(unit));
                    assert.equal(e.error(), 0n);
                });
                assert.equal(load(s, -8), cache);
            }
            const bad = e.unit(65n);
            new DataView(e.memory.buffer).setBigInt64(Number(bad) - 8, 0n, true);
            new Uint8Array(e.memory.buffer)[Number(load(bad, 0))] = 255;
            failure(read(bad, 0n), 'String index out of range');
        }
        failure(e.slice(e.text1(), 0n, 9n), 'String index out of range');
        """))
        #expect(run.status == 0, "\(run.stderr)")
    }
}
