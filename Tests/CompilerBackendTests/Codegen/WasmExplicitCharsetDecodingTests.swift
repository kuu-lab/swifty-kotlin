@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func decodeToStringCharsetPreservesJDKCodeUnitsAcrossAllNineTags() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        let wrappers: [(name: String, callee: String, arity: Int, canThrow: Bool)] = [
            ("charset", "__kk_bytearray_decodeToString_charset", 2, false),
            ("array", "kk_array_new", 1, false),
            ("set", "kk_array_set", 3, false),
            ("length", "kk_string_length", 1, false),
            ("char", "kk_string_get", 2, true),
        ]
        for (index, wrapper) in wrappers.enumerated() {
            let params = (0..<wrapper.arity).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
            }
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            body.append(.storeGlobal(value: int(0), symbol: lastError))
            let thrown = wrapper.canThrow ? arena.appendExpr(.unit) : nil
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(wrapper.callee), arguments: args,
                result: result, canThrow: wrapper.canThrow, thrownResult: thrown
            ))
            if let thrown {
                body.append(.storeGlobal(value: thrown, symbol: lastError))
            }
            body.append(.returnValue(result))
            function(Int32(index + 1), wrapper.name, params, body)
        }
        let error = arena.appendExpr(.unit)
        function(20, "lastError", [], [
            .loadGlobal(result: error, symbol: lastError), .returnValue(error),
        ])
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
        const cases=[[],[0,65,127,128,255],[0xC2,0xA2],[0xED,0xA0,0x80],[0xF0,0x9F,0x98,0x80],[0xEF,0xBB,0xBF,0],[0xFE,0xFF,0,65],[0xFF,0xFE,65,0],[0,65],[0xD8,0,0xDC,0],[0,0xD8,0,0xDC],[0xD8,0,0,65],[0xDC,0,0,65],[0xD8,0,0xD8,0,0xDC,0],[0xD8,0,65],[0,0,0xFE,0xFF,0,0,0,65],[0xFF,0xFE,0,0,65,0,0,0],[0,1,0xF6,0],[0,0xF6,1,0],[0,0,0xD8,0],[0,0x11,0,0],[0xFF,0xFF,0xFF,0xFF],[0,0,0,65,0,0,0],[0,0,0xFE,0xFF,0xFF,0xFE,0,0],[0,0xD8,0,0],[0,0,0xD8,0,0,0,0xDC,0],[0,0xD8,0,0,0,0xDC,0,0],[0,0,0xD8,0,0,0,0,65]];
        function make(bytes){
         const a=e.array(BigInt(bytes.length));
         bytes.forEach((v,i)=>e.set(a,BigInt(i),BigInt(v<128?v:v-256)));
         return a;
        }
        function units(s){
         return Array.from({length:Number(e.length(s))},(_,i)=>Number(e.char(s,BigInt(i))));
        }
        for(let i=0;i<cases.length;i++){
         const a=make(cases[i]);
         for(let tag=0;tag<9;tag++){
          const s=e.charset(a,BigInt(tag));
          assert.notEqual(s,0n);
          assert.equal(e.lastError(),0n);
          console.log(i+","+tag+":"+units(s).join(","));
         }
        }
        {
         for(const tag of [-1n,9n,9223372036854775807n]){
          assert.throws(()=>e.charset(make([65]),tag),WebAssembly.RuntimeError);
         }
         // Adjacent surrogate-valued UTF-32 words become one canonical scalar.
         const paired=e.charset(make([0,0,0xD8,0,0,0,0xDC,0]),7n);
         const v=new DataView(e.memory.buffer),p=Number(paired);
         assert.equal(v.getBigInt64(p+16,true),4n);
         assert.deepEqual(units(paired),[0xD800,0xDC00]);
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Pinned official Kotlin 2.4.20/JDK21: every charset including
        // malformed byte grouping, BOM, endianness and UTF-32 surrogates.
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
        1,0:0,65,127,65533,65533
        1,1:0,65,127,128,255
        1,2:0,65,127,65533,65533
        1,3:65,32640,65533
        1,4:65,32640,65533
        1,5:16640,32895,65533
        1,6:65533,65533
        1,7:65533,65533
        1,8:65533,65533
        2,0:162
        2,1:194,162
        2,2:65533,65533
        2,3:49826
        2,4:49826
        2,5:41666
        2,6:65533
        2,7:65533
        2,8:65533
        3,0:65533
        3,1:237,160,128
        3,2:65533,65533,65533
        3,3:60832,65533
        3,4:60832,65533
        3,5:41197,65533
        3,6:65533
        3,7:65533
        3,8:65533
        4,0:55357,56832
        4,1:240,159,152,128
        4,2:65533,65533,65533,65533
        4,3:61599,39040
        4,4:61599,39040
        4,5:40944,32920
        4,6:65533
        4,7:65533
        4,8:65533
        5,0:65279,0
        5,1:239,187,191,0
        5,2:65533,65533,65533,0
        5,3:61371,48896
        5,4:61371,48896
        5,5:48111,191
        5,6:65533
        5,7:65533
        5,8:65533
        6,0:65533,65533,0,65
        6,1:254,255,0,65
        6,2:65533,65533,0,65
        6,3:65
        6,4:65279,65
        6,5:65534,16640
        6,6:65533
        6,7:65533
        6,8:65533
        7,0:65533,65533,65,0
        7,1:255,254,65,0
        7,2:65533,65533,65,0
        7,3:65
        7,4:65534,16640
        7,5:65279,65
        7,6:65533
        7,7:65533
        7,8:65533
        8,0:0,65
        8,1:0,65
        8,2:0,65
        8,3:65
        8,4:65
        8,5:16640
        8,6:65533
        8,7:65533
        8,8:65533
        9,0:65533,0,65533,0
        9,1:216,0,220,0
        9,2:65533,0,65533,0
        9,3:55296,56320
        9,4:55296,56320
        9,5:216,220
        9,6:65533
        9,7:65533
        9,8:65533
        10,0:0,65533,0,65533
        10,1:0,216,0,220
        10,2:0,65533,0,65533
        10,3:216,220
        10,4:216,220
        10,5:55296,56320
        10,6:65533
        10,7:65533
        10,8:65533
        11,0:65533,0,0,65
        11,1:216,0,0,65
        11,2:65533,0,0,65
        11,3:65533
        11,4:65533
        11,5:216,16640
        11,6:65533
        11,7:65533
        11,8:65533
        12,0:65533,0,0,65
        12,1:220,0,0,65
        12,2:65533,0,0,65
        12,3:65533,65
        12,4:65533,65
        12,5:220,16640
        12,6:65533
        12,7:65533
        12,8:65533
        13,0:65533,0,65533,0,65533,0
        13,1:216,0,216,0,220,0
        13,2:65533,0,65533,0,65533,0
        13,3:65533,65533
        13,4:65533,65533
        13,5:216,216,220
        13,6:65533,65533
        13,7:65533,65533
        13,8:65533,65533
        14,0:65533,0,65
        14,1:216,0,65
        14,2:65533,0,65
        14,3:65533
        14,4:65533
        14,5:216,65533
        14,6:65533
        14,7:65533
        14,8:65533
        15,0:0,0,65533,65533,0,0,0,65
        15,1:0,0,254,255,0,0,0,65
        15,2:0,0,65533,65533,0,0,0,65
        15,3:0,65279,0,65
        15,4:0,65279,0,65
        15,5:0,65534,0,16640
        15,6:65
        15,7:65
        15,8:65533,65533
        16,0:65533,65533,0,0,65,0,0,0
        16,1:255,254,0,0,65,0,0,0
        16,2:65533,65533,0,0,65,0,0,0
        16,3:0,65,0
        16,4:65534,0,16640,0
        16,5:65279,0,65,0
        16,6:65
        16,7:65533,65533
        16,8:65
        17,0:0,1,65533,0
        17,1:0,1,246,0
        17,2:0,1,65533,0
        17,3:1,62976
        17,4:1,62976
        17,5:256,246
        17,6:55357,56832
        17,7:55357,56832
        17,8:65533
        18,0:0,65533,1,0
        18,1:0,246,1,0
        18,2:0,65533,1,0
        18,3:246,256
        18,4:246,256
        18,5:62976,1
        18,6:65533
        18,7:65533
        18,8:55357,56832
        19,0:0,0,65533,0
        19,1:0,0,216,0
        19,2:0,0,65533,0
        19,3:0,65533
        19,4:0,65533
        19,5:0,216
        19,6:55296
        19,7:55296
        19,8:65533
        20,0:0,17,0,0
        20,1:0,17,0,0
        20,2:0,17,0,0
        20,3:17,0
        20,4:17,0
        20,5:4352,0
        20,6:65533
        20,7:65533
        20,8:4352
        21,0:65533,65533,65533,65533
        21,1:255,255,255,255
        21,2:65533,65533,65533,65533
        21,3:65535,65535
        21,4:65535,65535
        21,5:65535,65535
        21,6:65533
        21,7:65533
        21,8:65533
        22,0:0,0,0,65,0,0,0
        22,1:0,0,0,65,0,0,0
        22,2:0,0,0,65,0,0,0
        22,3:0,65,0,65533
        22,4:0,65,0,65533
        22,5:0,16640,0,65533
        22,6:65,65533
        22,7:65,65533
        22,8:65533,65533
        23,0:0,0,65533,65533,65533,65533,0,0
        23,1:0,0,254,255,255,254,0,0
        23,2:0,0,65533,65533,65533,65533,0,0
        23,3:0,65279,65534,0
        23,4:0,65279,65534,0
        23,5:0,65534,65279,0
        23,6:65533
        23,7:65533
        23,8:65533,65279
        24,0:0,65533,0,0
        24,1:0,216,0,0
        24,2:0,65533,0,0
        24,3:216,0
        24,4:216,0
        24,5:65533
        24,6:65533
        24,7:65533
        24,8:55296
        25,0:0,0,65533,0,0,0,65533,0
        25,1:0,0,216,0,0,0,220,0
        25,2:0,0,65533,0,0,0,65533,0
        25,3:0,65533,65533
        25,4:0,65533,65533
        25,5:0,216,0,220
        25,6:55296,56320
        25,7:55296,56320
        25,8:65533,65533
        26,0:0,65533,0,0,0,65533,0,0
        26,1:0,216,0,0,0,220,0,0
        26,2:0,65533,0,0,0,65533,0,0
        26,3:216,0,220,0
        26,4:216,0,220,0
        26,5:65533,65533,0
        26,6:65533,65533
        26,7:65533,65533
        26,8:55296,56320
        27,0:0,0,65533,0,0,0,0,65
        27,1:0,0,216,0,0,0,0,65
        27,2:0,0,65533,0,0,0,0,65
        27,3:0,65533,65
        27,4:0,65533,65
        27,5:0,216,0,16640
        27,6:55296,65
        27,7:55296,65
        27,8:65533,65533
        """
        #expect(output.stdout == expected + "\n")
    }
}
