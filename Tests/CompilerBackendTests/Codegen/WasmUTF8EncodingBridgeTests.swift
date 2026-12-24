@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func encodeToByteArrayRangePreservesSignedUTF8AndUTF16Boundaries() throws {
        let arena = KIRArena()
        let type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let wrappers: [(name: String, callee: String, arity: Int)] = [
            ("encode", "__kk_string_encodeToByteArray_range_flat", 3),
            ("char", "__kk_wasm_char_to_string", 1),
            ("concat", "__kk_string_concat_flat", 2),
            ("size", "kk_array_size", 1),
            ("get", "kk_array_get", 2),
            ("typeID", "kk_object_type_id", 1),
        ]
        for (index, wrapper) in wrappers.enumerated() {
            let params = (0..<wrapper.arity).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
            }
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(wrapper.callee), arguments: args,
                result: result, canThrow: false, thrownResult: nil
            ))
            body.append(.returnValue(result))
            function(Int32(index + 1), wrapper.name, params, body)
        }
        let literal = KIRExprKind.stringLiteral(interner.intern(""))
        let value = arena.appendExpr(literal)
        function(20, "empty", [], [.constValue(result: value, value: literal), .returnValue(value)])
        let hash = Int64(bitPattern: StableFNV1a64.digest("kotlin.ByteArray")) & ((Int64(1) << 55) - 1)
        let id = arena.appendExpr(.intLiteral(hash == 0 ? 1 : hash))
        function(21, "byteArrayType", [], [.returnValue(id)])
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import fs from "node:fs";
        import assert from "node:assert/strict";
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{});
        const e=instance.exports;
        function make(units){
         let s=e.empty();
         for(const u of units)s=e.concat(s,e.char(BigInt(u)));
         return s;
        }
        const cases=[[],[0,65,127,128,2047,2048,65535],[55357,56832],[65,55357,56832,66],[55296],[56320],[55296,65,56320],[55296,55296,56320,56320],[233,769,0],[0xe800,0xe000,0xfffd],[0xdbff,0xdfff]];
        let supported=true;
        for(let i=0;i<cases.length;i++){
         const s=make(cases[i]);
         for(let start=0;start<=cases[i].length;start++)for(let end=start;end<=cases[i].length;end++){
          const result=e.encode(s,BigInt(start),BigInt(end));
          if(!result){console.log(i+","+start+","+end+":stub-zero");supported=false;continue;}
          assert.equal(e.typeID(result),e.byteArrayType());
          const length=Number(e.size(result));
          const bytes=Array.from({length},(_,j)=>String(e.get(result,BigInt(j))));
          assert.notEqual(result,e.encode(s,BigInt(start),BigInt(end)));
          console.log(i+","+start+","+end+":"+bytes.join(","));
         }
        }
        // Verify that encoding pairs logical UTF-16, even if a previous producer
        // represented adjacent surrogate halves as two WTF-8 scalars. The test
        // constructs an alternate owned payload before any String read.
        if(supported){
         const alternate=make([0x6c34,0x6c34]);
         const memory=new DataView(e.memory.buffer),data=Number(memory.getBigInt64(Number(alternate),true));
         assert.equal(memory.getBigInt64(Number(alternate)+16,true),6n);
         new Uint8Array(e.memory.buffer,data,6).set([0xed,0xa0,0xbd,0xed,0xb8,0x80]);
         const a=e.encode(alternate,0n,2n);
         assert.equal(e.size(a),4n);
         assert.deepEqual([0n,1n,2n,3n].map(i=>e.get(a,i)),[-16n,-97n,-104n,-128n]);
         const b=e.encode(alternate,0n,1n);
         assert.equal(e.size(b),1n);assert.equal(e.get(b,0n),63n);
        }
        if(supported){
         for (const [start,end] of [[-1n,0n],[2n,1n],[0n,2n]]) {
          const bad=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]), {})).instance.exports;
          const s=bad.char(65n);
          assert.throws(()=>bad.encode(s,start,end),WebAssembly.RuntimeError);
         }
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Official Kotlin 2.4.20: every ordered UTF-16 subspan of these
        // representative strings, including split and isolated surrogates.
        let expected = """
        0,0,0:
        1,0,0:
        1,0,1:0
        1,0,2:0,65
        1,0,3:0,65,127
        1,0,4:0,65,127,-62,-128
        1,0,5:0,65,127,-62,-128,-33,-65
        1,0,6:0,65,127,-62,-128,-33,-65,-32,-96,-128
        1,0,7:0,65,127,-62,-128,-33,-65,-32,-96,-128,-17,-65,-65
        1,1,1:
        1,1,2:65
        1,1,3:65,127
        1,1,4:65,127,-62,-128
        1,1,5:65,127,-62,-128,-33,-65
        1,1,6:65,127,-62,-128,-33,-65,-32,-96,-128
        1,1,7:65,127,-62,-128,-33,-65,-32,-96,-128,-17,-65,-65
        1,2,2:
        1,2,3:127
        1,2,4:127,-62,-128
        1,2,5:127,-62,-128,-33,-65
        1,2,6:127,-62,-128,-33,-65,-32,-96,-128
        1,2,7:127,-62,-128,-33,-65,-32,-96,-128,-17,-65,-65
        1,3,3:
        1,3,4:-62,-128
        1,3,5:-62,-128,-33,-65
        1,3,6:-62,-128,-33,-65,-32,-96,-128
        1,3,7:-62,-128,-33,-65,-32,-96,-128,-17,-65,-65
        1,4,4:
        1,4,5:-33,-65
        1,4,6:-33,-65,-32,-96,-128
        1,4,7:-33,-65,-32,-96,-128,-17,-65,-65
        1,5,5:
        1,5,6:-32,-96,-128
        1,5,7:-32,-96,-128,-17,-65,-65
        1,6,6:
        1,6,7:-17,-65,-65
        1,7,7:
        2,0,0:
        2,0,1:63
        2,0,2:-16,-97,-104,-128
        2,1,1:
        2,1,2:63
        2,2,2:
        3,0,0:
        3,0,1:65
        3,0,2:65,63
        3,0,3:65,-16,-97,-104,-128
        3,0,4:65,-16,-97,-104,-128,66
        3,1,1:
        3,1,2:63
        3,1,3:-16,-97,-104,-128
        3,1,4:-16,-97,-104,-128,66
        3,2,2:
        3,2,3:63
        3,2,4:63,66
        3,3,3:
        3,3,4:66
        3,4,4:
        4,0,0:
        4,0,1:63
        4,1,1:
        5,0,0:
        5,0,1:63
        5,1,1:
        6,0,0:
        6,0,1:63
        6,0,2:63,65
        6,0,3:63,65,63
        6,1,1:
        6,1,2:65
        6,1,3:65,63
        6,2,2:
        6,2,3:63
        6,3,3:
        7,0,0:
        7,0,1:63
        7,0,2:63,63
        7,0,3:63,-16,-112,-128,-128
        7,0,4:63,-16,-112,-128,-128,63
        7,1,1:
        7,1,2:63
        7,1,3:-16,-112,-128,-128
        7,1,4:-16,-112,-128,-128,63
        7,2,2:
        7,2,3:63
        7,2,4:63,63
        7,3,3:
        7,3,4:63
        7,4,4:
        8,0,0:
        8,0,1:-61,-87
        8,0,2:-61,-87,-52,-127
        8,0,3:-61,-87,-52,-127,0
        8,1,1:
        8,1,2:-52,-127
        8,1,3:-52,-127,0
        8,2,2:
        8,2,3:0
        8,3,3:
        9,0,0:
        9,0,1:-18,-96,-128
        9,0,2:-18,-96,-128,-18,-128,-128
        9,0,3:-18,-96,-128,-18,-128,-128,-17,-65,-67
        9,1,1:
        9,1,2:-18,-128,-128
        9,1,3:-18,-128,-128,-17,-65,-67
        9,2,2:
        9,2,3:-17,-65,-67
        9,3,3:
        10,0,0:
        10,0,1:63
        10,0,2:-12,-113,-65,-65
        10,1,1:
        10,1,2:63
        10,2,2:
        """ + "\n"
        #expect(output.stdout == expected)
    }
}
