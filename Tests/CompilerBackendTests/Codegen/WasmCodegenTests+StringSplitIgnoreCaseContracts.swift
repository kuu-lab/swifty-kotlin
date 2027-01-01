@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test(arguments: [TargetTriple.wasmJS, .wasmWASI], [false, true])
    func stringSplitPreservesKotlinUTF16AndLimits(target: TargetTriple, ignoreCase: Bool) throws {
        let arena = KIRArena()
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations([
            ("split", "__kk_string_split_limit", 4),
            ("size", "__kk_list_size", 1), ("get", "__kk_list_get", 2),
            ("rawChar", "__kk_wasm_char_to_string", 1),
            ("concat", "__kk_string_concat_flat", 2),
            ("length", "kk_string_length", 1), ("char", "kk_string_get", 2),
        ], arena: arena, type: TypeSystem().anyType, interner: interner,
           declarations: &declarations, buildWrapper: makeFunction)
        let empty = KIRExprKind.stringLiteral(interner.intern(""))
        let value = arena.appendExpr(empty)
        declarations.append(arena.appendDecl(.function(makeFunction(
            symbol: SymbolID(rawValue: 20), name: "empty", params: [],
            body: [.constValue(result: value, value: empty), .returnValue(value)]
        ))))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let result = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: target, diagnostics: nil
        )
        #expect(result.stubbedCallees.isEmpty)
        guard result.stubbedCallees.isEmpty, nodePath() != nil else { return }
        let run = try runUnderNode(result.bytes, script: """
            import assert from 'node:assert/strict';
            import fs from 'node:fs';
            import { WASI } from 'node:wasi';
            const wasi = \(target.isWASI) ? new WASI({version:"preview1",args:[],env:{}}) : null;
            const {instance} = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
                wasi ? {wasi_snapshot_preview1:wasi.wasiImport} : {});
            if (wasi) wasi.initialize(instance);
            const e=instance.exports, fold=\(ignoreCase ? "1n" : "0n");
            const cases = [
                ["ascii", [97, 88, 98, 120, 99], [120], true],
                ["edges", [88, 97, 120, 88], [120], true],
                ["multi", [97, 88, 88, 98, 120, 120, 67, 120, 120], [120, 120], true],
                ["overlap", [97, 65, 97, 65, 97], [97, 97], true],
                ["no-match", [97, 65, 98], [122], true],
                ["whole", [65, 98, 67], [97, 98, 99], true],
                ["empty-source", [], [120], true],
                ["empty-delimiter", [65, 55357, 56832, 233], [], true],
                ["empty-both", [], [], true],
                ["sigma", [931, 97, 963, 66, 962], [962], true],
                ["turkish", [73, 45, 65, 305, 45, 66, 304, 45, 67, 105], [304], true],
                ["kelvin", [8490, 97, 75, 98, 107, 99], [107], true],
                ["accent", [101, 769, 233, 65, 201], [233], true],
                ["no-expansion", [223, 83, 83, 7838, 115, 115], [115, 115], true],
                ["deseret", [120, 55297, 56320, 89, 55297, 56360, 122], [55297, 56360], true],
                ["osage", [55297, 56496, 120, 55297, 56536], [55297, 56496], true],
                ["partial-high", [55357, 56832, 97, 55357, 98, 55357, 56832], [55357], false],
                ["partial-low", [55357, 56832, 97, 56832, 98, 55357, 56832], [56832], false],
                ["isolated", [55297, 88, 56360, 120, 55297], [120], true],
                ["nul", [97, 0, 66, 0], [0], true],
            ];
            const string = units => units.reduce((s,u)=>e.concat(s,e.rawChar(BigInt(u))), e.empty());
            const units = s => Array.from({length:Number(e.length(s))},(_,i)=>Number(e.char(s,BigInt(i))));
            const fields = l => Array.from({length:Number(e.size(l))},(_,i)=>JSON.stringify(units(e.get(l,BigInt(i))))).join('|');
            for (const [name,source,needle,exact] of cases) {
                // Partial surrogate delimiters are scoped only to the new
                // case-insensitive route; retain existing exact-path controls.
                if (!fold && !exact) continue;
                const s=string(source), n=string(needle);
                let hash=14695981039346656037n,count=0;
                for(const limit of [0n,1n,2n,3n,6n,2147483647n]) {
                    const row=fold+':'+name+':'+limit+':'+fields(e.split(s,n,fold,limit));
                    for (const c of row+String.fromCharCode(10))
                        hash=BigInt.asUintN(64,(hash^BigInt(c.charCodeAt(0)))*1099511628211n);
                    assert.deepEqual(units(s),source);
                    assert.deepEqual(units(n),needle);
                    count++;
                }
                console.log(name+':'+count+':'+hash.toString(16));
            }
            """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Pinned Kotlin 2.4.20 results hashed over every field's exact UTF-16
        // units and limit, including leading/trailing empties and source spelling.
        let expected = ignoreCase ? """
            ascii:6:9736f054a49cef09
            edges:6:a8aa42a0b0523cd9
            multi:6:5db6cb1b24cb3cb9
            overlap:6:d7f33314121755a6
            no-match:6:20538041cd24ccd9
            whole:6:e46bdf0e5063b42e
            empty-source:6:f45d644fdd9ada15
            empty-delimiter:6:aee287d960eb6b2f
            empty-both:6:adb46adf7d7124d
            sigma:6:c4419bca525be92d
            turkish:6:fc98226f98cd3bb2
            kelvin:6:bb49896ea53785cc
            accent:6:878cc14cee57bb05
            no-expansion:6:143204b4896d7347
            deseret:6:b17f0fd35a5fc673
            osage:6:75619f4ebb213dab
            partial-high:6:a6fcd77d06452993
            partial-low:6:859668d6ff3c7e37
            isolated:6:b89c1264656f629f
            nul:6:d983537f84c7626b
            """ : """
            ascii:6:e160cb0dcd47ffc
            edges:6:308cff114f7b6d22
            multi:6:d35c748699fc89e1
            overlap:6:45e4f1af4db661a3
            no-match:6:9cc396f2c2a13ad1
            whole:6:f5c5d61b9d994d7f
            empty-source:6:ea02b38811ff82bd
            empty-delimiter:6:3334fc11cd0ee07
            empty-both:6:6381d0e725b856f3
            sigma:6:30aae768e095012e
            turkish:6:67885dd862b07d8
            kelvin:6:aaafd4fc9efcfb15
            accent:6:4363114cd76af313
            no-expansion:6:1372567e0384e917
            deseret:6:2e21efc9968102bd
            osage:6:5945453aed9ef581
            isolated:6:c86b81442b5a32e4
            nul:6:b2f13deeb7807de7
            """
        #expect(output.stdout == expected + "\n")
    }
}
