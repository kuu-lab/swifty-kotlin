@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func encodeToByteArrayCharsetPreservesSignedBytesAcrossAllNineTags() throws {
        let arena = KIRArena()
        let type = TypeSystem().anyType
        var declarations: [KIRDeclID] = []
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let wrappers: [(name: String, callee: String, arity: Int)] = [
            ("charset", "__kk_string_encodeToByteArray_charset_flat", 2),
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
        const cases=[[],[65,66,67],[0,127,128,255,256],[0x20AC,0xFFFF],[0xD83D,0xDE00],[0xD800],[0xDC00],[0xD800,65],[65,0xDC00],[0xD800,0xD800,0xDC00,0xDC00],[65,0xD83D,0xDE00,66,0xD800,0xDC00,0xFEFF]];
        for(let i=0;i<cases.length;i++){
         const s=make(cases[i]);
         for(let tag=0;tag<9;tag++){
          const result=e.charset(s,BigInt(tag));
          assert.notEqual(result,0n);
          assert.equal(e.typeID(result),e.byteArrayType());
          const length=Number(e.size(result));
          const bytes=Array.from({length},(_,j)=>String(e.get(result,BigInt(j))));
          assert.notEqual(result,e.charset(s,BigInt(tag)));
          console.log(i+","+tag+":"+bytes.join(","));
         }
        }
        {
         const malformed=make([0xD800]);
         for(const tag of [-1n,9n,9223372036854775807n]){
          const a=e.charset(malformed,tag);assert.deepEqual([0n,1n,2n].map(i=>e.get(a,i)),[-17n,-65n,-67n]);assert.equal(e.size(a),3n);
         }
        }

        // A valid supplementary scalar can be represented by adjacent WTF-8
        // surrogate payloads; every charset must pair them before encoding.
        const alternate=make([0x6c34,0x6c34]);
        const memory=new DataView(e.memory.buffer),data=Number(memory.getBigInt64(Number(alternate),true));
        assert.equal(memory.getBigInt64(Number(alternate)+16,true),6n);
        new Uint8Array(e.memory.buffer,data,6).set([0xed,0xa0,0xbd,0xed,0xb8,0x80]);
        const pair=make([0xD83D,0xDE00]);
        for(let tag=0;tag<9;tag++){
         const a=e.charset(alternate,BigInt(tag)),b=e.charset(pair,BigInt(tag));
         const n=e.size(a);assert.equal(n,e.size(b));
         for(let i=0n;i<n;i++)assert.equal(e.get(a,i),e.get(b,i));
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Official Kotlin 2.4.20/JDK21 explicit charsets, including surrogate replacement.
        let expected = """
        0,0:
        0,1:
        0,2:
        0,3:
        0,4:
        0,5:
        0,6:
        0,7:
        0,8:
        1,0:65,66,67
        1,1:65,66,67
        1,2:65,66,67
        1,3:-2,-1,0,65,0,66,0,67
        1,4:0,65,0,66,0,67
        1,5:65,0,66,0,67,0
        1,6:0,0,0,65,0,0,0,66,0,0,0,67
        1,7:0,0,0,65,0,0,0,66,0,0,0,67
        1,8:65,0,0,0,66,0,0,0,67,0,0,0
        2,0:0,127,-62,-128,-61,-65,-60,-128
        2,1:0,127,-128,-1,63
        2,2:0,127,63,63,63
        2,3:-2,-1,0,0,0,127,0,-128,0,-1,1,0
        2,4:0,0,0,127,0,-128,0,-1,1,0
        2,5:0,0,127,0,-128,0,-1,0,0,1
        2,6:0,0,0,0,0,0,0,127,0,0,0,-128,0,0,0,-1,0,0,1,0
        2,7:0,0,0,0,0,0,0,127,0,0,0,-128,0,0,0,-1,0,0,1,0
        2,8:0,0,0,0,127,0,0,0,-128,0,0,0,-1,0,0,0,0,1,0,0
        3,0:-30,-126,-84,-17,-65,-65
        3,1:63,63
        3,2:63,63
        3,3:-2,-1,32,-84,-1,-1
        3,4:32,-84,-1,-1
        3,5:-84,32,-1,-1
        3,6:0,0,32,-84,0,0,-1,-1
        3,7:0,0,32,-84,0,0,-1,-1
        3,8:-84,32,0,0,-1,-1,0,0
        4,0:-16,-97,-104,-128
        4,1:63
        4,2:63
        4,3:-2,-1,-40,61,-34,0
        4,4:-40,61,-34,0
        4,5:61,-40,0,-34
        4,6:0,1,-10,0
        4,7:0,1,-10,0
        4,8:0,-10,1,0
        5,0:63
        5,1:63
        5,2:63
        5,3:-2,-1,-1,-3
        5,4:-1,-3
        5,5:-3,-1
        5,6:0,0,-1,-3
        5,7:0,0,-1,-3
        5,8:-3,-1,0,0
        6,0:63
        6,1:63
        6,2:63
        6,3:-2,-1,-1,-3
        6,4:-1,-3
        6,5:-3,-1
        6,6:0,0,-1,-3
        6,7:0,0,-1,-3
        6,8:-3,-1,0,0
        7,0:63,65
        7,1:63,65
        7,2:63,65
        7,3:-2,-1,-1,-3,0,65
        7,4:-1,-3,0,65
        7,5:-3,-1,65,0
        7,6:0,0,-1,-3,0,0,0,65
        7,7:0,0,-1,-3,0,0,0,65
        7,8:-3,-1,0,0,65,0,0,0
        8,0:65,63
        8,1:65,63
        8,2:65,63
        8,3:-2,-1,0,65,-1,-3
        8,4:0,65,-1,-3
        8,5:65,0,-3,-1
        8,6:0,0,0,65,0,0,-1,-3
        8,7:0,0,0,65,0,0,-1,-3
        8,8:65,0,0,0,-3,-1,0,0
        9,0:63,-16,-112,-128,-128,63
        9,1:63,63,63
        9,2:63,63,63
        9,3:-2,-1,-1,-3,-40,0,-36,0,-1,-3
        9,4:-1,-3,-40,0,-36,0,-1,-3
        9,5:-3,-1,0,-40,0,-36,-3,-1
        9,6:0,0,-1,-3,0,1,0,0,0,0,-1,-3
        9,7:0,0,-1,-3,0,1,0,0,0,0,-1,-3
        9,8:-3,-1,0,0,0,0,1,0,-3,-1,0,0
        10,0:65,-16,-97,-104,-128,66,-16,-112,-128,-128,-17,-69,-65
        10,1:65,63,66,63,63
        10,2:65,63,66,63,63
        10,3:-2,-1,0,65,-40,61,-34,0,0,66,-40,0,-36,0,-2,-1
        10,4:0,65,-40,61,-34,0,0,66,-40,0,-36,0,-2,-1
        10,5:65,0,61,-40,0,-34,66,0,0,-40,0,-36,-1,-2
        10,6:0,0,0,65,0,1,-10,0,0,0,0,66,0,1,0,0,0,0,-2,-1
        10,7:0,0,0,65,0,1,-10,0,0,0,0,66,0,1,0,0,0,0,-2,-1
        10,8:65,0,0,0,0,-10,1,0,66,0,0,0,0,0,1,0,-1,-2,0,0
        """
        #expect(output.stdout == expected + "\n")
    }
}
