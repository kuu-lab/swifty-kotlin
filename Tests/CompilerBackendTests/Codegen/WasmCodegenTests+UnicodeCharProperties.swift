@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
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
