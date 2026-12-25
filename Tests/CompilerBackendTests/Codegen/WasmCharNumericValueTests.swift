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
