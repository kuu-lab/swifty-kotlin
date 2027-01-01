@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test(arguments: [TargetTriple.wasmJS, .wasmWASI], [false, true])
    func stringNeedleSearchMatchesKotlinUTF16(target: TargetTriple, ignoreCase: Bool) throws {
        let arena = KIRArena()
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations([
            ("forward", "__kk_wasm_string_index_of", 4),
            ("backward", "__kk_wasm_string_last_index_of", 4),
            ("backwardDefault", "__kk_wasm_string_last_index_of_nostart", 3),
            ("forwardChar", "__kk_wasm_string_index_of_char", 4),
            ("backwardChar", "__kk_wasm_string_last_index_of_char", 4),
            ("rawChar", "__kk_wasm_char_to_string", 1),
            ("concat", "__kk_string_concat_flat", 2),
        ], arena: arena, type: TypeSystem().anyType, interner: interner,
           declarations: &declarations, buildWrapper: makeFunction)
        let empty = KIRExprKind.stringLiteral(interner.intern(""))
        let emptyValue = arena.appendExpr(empty)
        declarations.append(arena.appendDecl(.function(makeFunction(
            symbol: SymbolID(rawValue: 20), name: "empty", params: [],
            body: [.constValue(result: emptyValue, value: empty), .returnValue(emptyValue)]
        ))))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let result = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: target, diagnostics: nil
        )
        #expect(result.stubbedCallees.isEmpty)
        guard result.stubbedCallees.isEmpty, nodePath() != nil else { return }
        let run = try runUnderNode(result.bytes, script: """
            import fs from 'node:fs';
            import { WASI } from 'node:wasi';
            const wasi = \(target.isWASI) ? new WASI({version:"preview1",args:[],env:{}}) : null;
            const {instance} = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
                wasi ? {wasi_snapshot_preview1:wasi.wasiImport} : {});
            if (wasi) wasi.initialize(instance);
            const e=instance.exports, fold=\(ignoreCase ? "1n" : "0n");
            const cases = [
                ["ascii", [97, 88, 98, 120, 99], [120]],
                ["accent", [233, 201, 233], [201]],
                ["sigma", [931, 963, 962, 963], [962]],
                ["kelvin", [75, 8490, 107, 75], [8490]],
                ["turkish", [73, 305, 304, 105], [304]],
                ["long-s", [83, 383, 115], [383]],
                ["no-expansion", [83, 83, 223, 115, 115], [223]],
                ["no-canonical", [101, 769, 233, 201], [201]],
                ["deseret", [120, 55297, 56320, 55297, 56360, 121], [55297, 56360]],
                ["osage", [55297, 56496, 55297, 56536, 122], [55297, 56496]],
                ["mixed", [120, 65, 55297, 56320, 66, 95, 97, 55297, 56360, 98], [97, 55297, 56360, 98]],
                ["high-unit", [55297, 56320, 55297, 56360], [55297]],
                ["low-unit", [55297, 56320, 55297, 56360], [56360]],
                ["isolated", [55297, 120, 55297, 56360, 55297], [55297, 120]],
                ["partial-span", [55297, 56320, 55297], [55297]],
                ["different-scalar", [55297, 56321, 55297, 56361, 55297, 56360], [55297, 56320]],
            ];
            const string = units => units.slice(1).reduce((s,u)=>e.concat(s,e.rawChar(BigInt(u))),e.rawChar(BigInt(units[0])));
            for (const [name,source,needle] of cases) {
                const s=string(source), n=string(needle), output=[];
                for(let i=-1;i<=source.length+1;i++) {
                    const start=BigInt(i);
                    output.push(e.forward(s,n,start,fold)+'/'+e.backward(s,n,start,fold));
                }
                console.log(name+':'+output.join(','));
                if (needle.length===1) {
                    output.length=0;
                    for(let i=-1;i<=source.length+1;i++) {
                        const start=BigInt(i), c=BigInt(needle[0]);
                        output.push(e.forwardChar(s,c,start,fold)+'/'+e.backwardChar(s,c,start,fold));
                    }
                    console.log('char-'+name+':'+output.join(','));
                }
            }
            const empty=e.empty(), starts=[-2147483648n,-1n,0n,1n,2n,3n,4n,2147483647n];
            for (const [name,s] of [["empty",empty],["supplementary",string([65,55297,56320])]]) {
                const output=starts.map(start=>e.forward(s,empty,start,fold)+'/'+e.backward(s,empty,start,fold));
                console.log(name+':'+output.join(',')+';default='+e.backwardDefault(s,empty,fold));
            }
            """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Pinned Kotlin 2.4.20/JRE 21 String.indexOf and lastIndexOf, preserving
        // raw UTF-16 units and the complete supplementary comparison span.
        let expected = ignoreCase ? """
            ascii:1/-1,1/-1,1/1,3/1,3/3,-1/3,-1/3,-1/3
            char-ascii:1/-1,1/-1,1/1,3/1,3/3,-1/3,-1/3,-1/3
            accent:0/-1,0/0,1/1,2/2,-1/2,-1/2
            char-accent:0/-1,0/0,1/1,2/2,-1/2,-1/2
            sigma:0/-1,0/0,1/1,2/2,3/3,-1/3,-1/3
            char-sigma:0/-1,0/0,1/1,2/2,3/3,-1/3,-1/3
            kelvin:0/-1,0/0,1/1,2/2,3/3,-1/3,-1/3
            char-kelvin:0/-1,0/0,1/1,2/2,3/3,-1/3,-1/3
            turkish:0/-1,0/0,1/1,2/2,3/3,-1/3,-1/3
            char-turkish:0/-1,0/0,1/1,2/2,3/3,-1/3,-1/3
            long-s:0/-1,0/0,1/1,2/2,-1/2,-1/2
            char-long-s:0/-1,0/0,1/1,2/2,-1/2,-1/2
            no-expansion:2/-1,2/-1,2/-1,2/2,-1/2,-1/2,-1/2,-1/2
            char-no-expansion:2/-1,2/-1,2/-1,2/2,-1/2,-1/2,-1/2,-1/2
            no-canonical:2/-1,2/-1,2/-1,2/2,3/3,-1/3,-1/3
            char-no-canonical:2/-1,2/-1,2/-1,2/2,3/3,-1/3,-1/3
            deseret:1/-1,1/-1,1/1,3/1,3/3,-1/3,-1/3,-1/3,-1/3
            osage:0/-1,0/0,2/0,2/2,-1/2,-1/2,-1/2,-1/2
            mixed:1/-1,1/-1,1/1,6/1,6/1,6/1,6/1,6/6,-1/6,-1/6,-1/6,-1/6,-1/6
            high-unit:0/-1,0/0,2/0,2/2,-1/2,-1/2,-1/2
            char-high-unit:0/-1,0/0,2/0,2/2,-1/2,-1/2,-1/2
            low-unit:3/-1,3/-1,3/-1,3/-1,3/3,-1/3,-1/3
            char-low-unit:3/-1,3/-1,3/-1,3/-1,3/3,-1/3,-1/3
            isolated:0/-1,0/0,-1/0,-1/0,-1/0,-1/0,-1/0,-1/0
            partial-span:0/-1,0/0,2/0,2/2,-1/2,-1/2
            char-partial-span:0/-1,0/0,2/0,2/2,-1/2,-1/2
            different-scalar:4/-1,4/-1,4/-1,4/-1,4/-1,4/4,-1/4,-1/4,-1/4
            empty:0/-1,0/-1,0/-1,-1/-1,-1/-1,-1/-1,-1/-1,-1/-1;default=-1
            supplementary:0/-1,0/-1,0/0,1/1,2/2,3/2,-1/2,-1/2;default=2
            """ : """
            ascii:3/-1,3/-1,3/-1,3/-1,3/3,-1/3,-1/3,-1/3
            char-ascii:3/-1,3/-1,3/-1,3/-1,3/3,-1/3,-1/3,-1/3
            accent:1/-1,1/-1,1/1,-1/1,-1/1,-1/1
            char-accent:1/-1,1/-1,1/1,-1/1,-1/1,-1/1
            sigma:2/-1,2/-1,2/-1,2/2,-1/2,-1/2,-1/2
            char-sigma:2/-1,2/-1,2/-1,2/2,-1/2,-1/2,-1/2
            kelvin:1/-1,1/-1,1/1,-1/1,-1/1,-1/1,-1/1
            char-kelvin:1/-1,1/-1,1/1,-1/1,-1/1,-1/1,-1/1
            turkish:2/-1,2/-1,2/-1,2/2,-1/2,-1/2,-1/2
            char-turkish:2/-1,2/-1,2/-1,2/2,-1/2,-1/2,-1/2
            long-s:1/-1,1/-1,1/1,-1/1,-1/1,-1/1
            char-long-s:1/-1,1/-1,1/1,-1/1,-1/1,-1/1
            no-expansion:2/-1,2/-1,2/-1,2/2,-1/2,-1/2,-1/2,-1/2
            char-no-expansion:2/-1,2/-1,2/-1,2/2,-1/2,-1/2,-1/2,-1/2
            no-canonical:3/-1,3/-1,3/-1,3/-1,3/3,-1/3,-1/3
            char-no-canonical:3/-1,3/-1,3/-1,3/-1,3/3,-1/3,-1/3
            deseret:3/-1,3/-1,3/-1,3/-1,3/3,-1/3,-1/3,-1/3,-1/3
            osage:0/-1,0/0,-1/0,-1/0,-1/0,-1/0,-1/0,-1/0
            mixed:6/-1,6/-1,6/-1,6/-1,6/-1,6/-1,6/-1,6/6,-1/6,-1/6,-1/6,-1/6,-1/6
            high-unit:0/-1,0/0,2/0,2/2,-1/2,-1/2,-1/2
            char-high-unit:0/-1,0/0,2/0,2/2,-1/2,-1/2,-1/2
            low-unit:3/-1,3/-1,3/-1,3/-1,3/3,-1/3,-1/3
            char-low-unit:3/-1,3/-1,3/-1,3/-1,3/3,-1/3,-1/3
            isolated:0/-1,0/0,-1/0,-1/0,-1/0,-1/0,-1/0,-1/0
            partial-span:0/-1,0/0,2/0,2/2,-1/2,-1/2
            char-partial-span:0/-1,0/0,2/0,2/2,-1/2,-1/2
            different-scalar:-1/-1,-1/-1,-1/-1,-1/-1,-1/-1,-1/-1,-1/-1,-1/-1,-1/-1
            empty:0/-1,0/-1,0/0,0/0,0/0,0/0,0/0,0/0;default=-1
            supplementary:0/-1,0/-1,0/0,1/1,2/2,3/3,3/3,3/3;default=2
            """
        #expect(output.stdout == expected + "\n")
    }
}
