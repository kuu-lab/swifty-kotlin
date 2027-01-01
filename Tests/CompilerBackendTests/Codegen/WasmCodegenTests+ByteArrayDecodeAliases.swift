import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func byteArrayDecodeAliasesPreserveReplacementAndRawRangeFailures() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let error = SymbolID(rawValue: 80)
        var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner,
            initialDeclarations: [arena.appendDecl(.global(KIRGlobal(symbol: error, type: type)))],
            buildWrapper: makeFunction)
        let wrappers: [(String, String, Int, Bool)] = [
            ("all", "__kk_bytearray_decodeToString", 1, false),
            ("range", "__kk_bytearray_decodeToString_range", 3, true),
            ("canonical", "__kk_bytearray_decodeToString_range_throw", 4, true),
            ("array", "kk_array_new", 1, false), ("set", "kk_array_set", 3, false),
            ("length", "kk_string_length", 1, false), ("char", "kk_string_get", 2, true),
            ("message", "__kk_throwable_message", 1, false), ("typeID", "kk_object_type_id", 1, false),
        ]
        for (i, w) in wrappers.enumerated() {
            let p = fixture.param(w.2)
            let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(a, p).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let thrown = w.3 ? arena.appendExpr(.unit) : nil
            body.append(.storeGlobal(value: fixture.int(0), symbol: error))
            let result = fixture.call(w.1, a, &body, thrown: thrown)
            if let thrown { body.append(.storeGlobal(value: thrown, symbol: error)) }
            body.append(.returnValue(result))
            fixture.function(Int32(i + 1), w.0, p, body)
        }
        let last = arena.appendExpr(.unit)
        fixture.function(20, "error", [], [.loadGlobal(result: last, symbol: error), .returnValue(last)])
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let wasi = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
            target: .wasmWASI, diagnostics: nil)
        #expect(wasi.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            import assert from 'node:assert/strict';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const e=(await WebAssembly.instantiate(mod,{})).exports;
            const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
            const cases=[[],[0,65,127],[0xC2,0xA2],[0xE2,0x82,0xAC],[0xF0,0x9F,0x98,0x80],[0x61,0xF0,0x9F,0x98,0x80,0x62],[0xC3,0x28],[0xE2,0x82],[0xE2,0x82,0x41],[0xED,0xA0,0x80],[0xED,0xA0,0x41],[0xED,0xB0,0x80,0xED,0xA0,0x80],[0xE0,0x80,0x80],[0xF0,0x80,0x80,0x80],[0xF4,0x90,0x80,0x80],[0xC0,0xAF,0x80,0xFF],[0xF5,0x80,0x80,0x80],[0xEF,0xBB,0xBF,0x00],[0xEF,0xBF,0xBF]];
            function make(bytes){const a=e.array(BigInt(bytes.length));bytes.forEach((v,i)=>e.set(a,BigInt(i),BigInt(v<128?v:v-256)));return a;}
            function units(s){return Array.from({length:Number(e.length(s))},(_,i)=>Number(e.char(s,BigInt(i)))).join(',');}
            function text(s){const v=new DataView(e.memory.buffer),p=Number(s);return new TextDecoder().decode(new Uint8Array(e.memory.buffer,Number(v.getBigInt64(p,true)),Number(v.getBigInt64(p+16,true))));}
            for(let i=0;i<cases.length;i++){
              const a=make(cases[i]),n=BigInt(cases[i].length);
              const all=e.all(a),range=e.range(a,0n,n);assert.equal(e.error(),0n);
              assert.equal(units(all),units(range));console.log(i+':'+units(all));
              for(let start=0n;start<=n;start++)for(let end=start;end<=n;end++){
                const alias=e.range(a,start,end);assert.equal(e.error(),0n);
                const expected=e.canonical(a,start,end,0n);assert.equal(e.error(),0n);
                assert.equal(units(alias),units(expected));
              }
            }
            // Raw Native ABI uses its own bounds message; this deliberately
            // does not assert the higher-level Kotlin source wrapper policy.
            const a=make([65,66,67]);
            for(const [start,end] of [[-1n,0n],[2n,1n],[0n,4n]]){
              const s=e.range(a,start,end),err=e.error();assert.notEqual(err,0n);
              assert.equal(e.typeID(err),hash('kotlin.IndexOutOfBoundsException'));
              assert.equal(text(e.message(err)),'startIndex='+start+', endIndex='+end+', size=3');
              assert.equal(e.length(s),0n);
              const good=e.range(a,0n,1n);assert.equal(e.error(),0n);assert.equal(units(good),'65');
            }
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        0:
        1:0,65,127
        2:162
        3:8364
        4:55357,56832
        5:97,55357,56832,98
        6:65533,40
        7:65533
        8:65533,65
        9:65533
        10:65533,65
        11:65533,65533
        12:65533,65533,65533
        13:65533,65533,65533,65533
        14:65533,65533,65533,65533
        15:65533,65533,65533,65533
        16:65533,65533,65533,65533
        17:65279,0
        18:65535
        """)
    }

    @Test func byteArrayDecodeAliasesRejectInvalidArity() {
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let ctx = WasmModuleContext(kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            var expected: [WasmStubRecord] = []
            for (callee, arity) in [("__kk_bytearray_decodeToString", 1), ("__kk_bytearray_decodeToString_range", 3)] {
                #expect(WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: arity))
                for invalid in [0, arity + 1] {
                    _ = ctx.emittedHelperIndex(for: callee, argumentCount: invalid)
                    expected.append(WasmStubRecord(callee: callee, argumentCount: invalid, target: target, reason: .invalidArity))
                }
            }
            #expect(ctx.unresolvedCallees == expected)
        }
    }
}
