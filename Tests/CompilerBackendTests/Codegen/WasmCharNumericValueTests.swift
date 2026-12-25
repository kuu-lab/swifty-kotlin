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

        // Independent host oracle matches RuntimeChar.__kk_char_numeric_value:
        // missing values are -1, non-representable numeric values are -2.
        let nativeValues: [[Int]] = (0...0x10FFFF).compactMap { cp in
            guard let scalar = UnicodeScalar(cp), let value = scalar.properties.numericValue else {
                return nil
            }
            let result = value.isFinite && value >= 0 && value == value.rounded()
                && value <= Double(Int32.max) ? Int(value) : -2
            return [cp, result]
        }
        let nativeJSON = try JSONSerialization.data(withJSONObject: nativeValues)
        let nativeCases = String(decoding: nativeJSON, as: UTF8.self)
        let run = try runUnderNode(emission.bytes, script: """
        import assert from "node:assert/strict";
        import fs from "node:fs";
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {});
        const e=instance.exports;
        const expected=new Map(\(nativeCases));
        for(let cp=0;cp<0x110000;cp++) {
            assert.equal(e.numeric(BigInt(cp)),BigInt(expected.get(cp)??-1),String(cp));
        }
        for(const cp of [-1n,-2147483648n,2147483647n,1114112n,-9223372036854775808n,9223372036854775807n]) {
            assert.equal(e.numeric(cp),-1n,String(cp));
        }
        // Kotlin 2.4.20 java.lang.Character.getNumericValue representative
        // stable cases. Its source wrapper tries digit(codePoint, 36) first.
        // Native and JDK Unicode-version/Unihan differences outside these
        // cases are not intentionally changed by the Wasm bridge.
        const stock=[
            [-1, -1],
            [-2147483648, -1],
            [2147483647, -1],
            [1114112, -1],
            [0, -1],
            [65, 10],
            [97, 10],
            [90, 35],
            [65313, 10],
            [65370, 35],
            [48, 0],
            [57, 9],
            [1637, 5],
            [2408, 2],
            [65305, 9],
            [120791, 9],
            [178, 2],
            [179, 3],
            [188, -2],
            [189, -2],
            [8547, 4],
            [8559, 1000],
            [8568, 9],
            [9320, 9],
            [9332, 1],
            [10111, 10],
            [3058, 1000],
            [65799, 1],
            [65834, 9000],
            [66336, 1],
            [68032, 1],
            [119520, 0],
            [128512, -1],
            [55296, -1],
            [57343, -1],
            [1114111, -1],
            [769, -1],
        ];
        for(const [cp,value] of stock){
            const digit=e.digit(BigInt(cp));
            const actual=digit>=0n?digit:e.numeric(BigInt(cp));
            assert.equal(actual,BigInt(value),String(cp));
        }
        console.log("1114112 Native scalar results, 6 invalid inputs, "+stock.length+" stock cases match");
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout == "1114112 Native scalar results, 6 invalid inputs, 37 stock cases match\n")
    }
}
