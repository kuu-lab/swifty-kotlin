@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test(arguments: [false, true])
    func decodeToStringRangePreservesJDKReplacementAndStrictExceptions(cinterop: Bool) throws {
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
            ("decode", cinterop ? "__kk_byteArray_toKString" : "__kk_bytearray_decodeToString_range_throw", 4, true),
            ("array", "kk_array_new", 1, false),
            ("set", "kk_array_set", 3, false),
            ("typeID", "kk_object_type_id", 1, false),
            ("message", "__kk_throwable_message", 1, false),
            ("assignable", "$__kk_wasm_is_assignable", 2, false),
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
        let types = [
            "java.nio.charset.MalformedInputException", "java.nio.charset.CharacterCodingException",
            "kotlin.text.CharacterCodingException", "kotlin.Exception", "kotlin.Throwable",
            "kotlin.IndexOutOfBoundsException",
        ]
        for (index, name) in types.enumerated() {
            function(Int32(index + 30), "errorType\(index)", [], [
                .returnValue(int(WasmRuntimeHelpers.stableNominalTypeID(name))),
            ])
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
        let run = try runUnderNode(emission.bytes, script: """
        import fs from "node:fs";
        import assert from "node:assert/strict";
        const {instance}=await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{});
        const e=instance.exports;
        const cases=[[],[0,65,127],[0xC2,0xA2],[0xE2,0x82,0xAC],[0xF0,0x9F,0x98,0x80],[0x61,0xF0,0x9F,0x98,0x80,0x62],[0xC3,0x28],[0xE2,0x82],[0xE2,0x82,0x41],[0xED,0xA0,0x80],[0xED,0xA0,0x41],[0xED,0xB0,0x80,0xED,0xA0,0x80],[0xE0,0x80,0x80],[0xF0,0x80,0x80,0x80],[0xF4,0x90,0x80,0x80],[0xC0,0xAF,0x80,0xFF],[0xF5,0x80,0x80,0x80],[0xEF,0xBB,0xBF,0x00],[0xEF,0xBF,0xBF]];
        function make(bytes){
         const a=e.array(BigInt(bytes.length));
         bytes.forEach((v,i)=>e.set(a,BigInt(i),BigInt(v<128?v:v-256)));
         return a;
        }
        function units(s){
         return Array.from({length:Number(e.length(s))},(_,i)=>Number(e.char(s,BigInt(i))));
        }
        function text(s){
         const v=new DataView(e.memory.buffer),p=Number(s);
         return new TextDecoder("utf-8",{fatal:true}).decode(new Uint8Array(e.memory.buffer,Number(v.getBigInt64(p,true)),Number(v.getBigInt64(p+16,true))));
        }
        let supported=true;
        for(let index=0;index<cases.length;index++){
         const a=make(cases[index]);
         for(let start=0;start<=cases[index].length;start++)for(let end=start;end<=cases[index].length;end++){
          const decoded=e.decode(a,BigInt(start),BigInt(end),0n),err=e.lastError();
          if(!decoded){supported=false;console.log(index+","+start+","+end+":stub-zero");continue;}
          assert.equal(err,0n);
          const nonStrict=units(decoded).join(",");
          const strict=e.decode(a,BigInt(start),BigInt(end),1n),error=e.lastError();
          let result;
          if(error){
           assert.equal(e.typeID(error),e.errorType0());
           for(let i=1;i<=4;i++)assert.equal(e.assignable(e.typeID(error),e["errorType"+i]()),1n);
           assert.equal(e.length(strict),0n);
           result="ERR:java.nio.charset.MalformedInputException:"+text(e.message(error));
          }else result=units(strict).join(",");
          console.log(index+","+start+","+end+":"+nonStrict+"|"+result);
         }
        }
        if(supported){
         const a=make([65,66,67]);
         for(const [start,end] of [[-1n,0n],[2n,1n],[0n,4n]]){
          const decoded=e.decode(a,start,end,0n),error=e.lastError();
          assert.notEqual(error,0n);
          assert.equal(e.typeID(error),e.errorType5());
          assert.equal(text(e.message(error)),"startIndex="+start+", endIndex="+end+", size=3");
          assert.equal(e.length(decoded),0n);
         }
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Kotlin 2.4.20: every ordered subspan of 19 valid/malformed byte
        // arrays, including nonstrict replacement and strict class/message.
        let expected = """
        0,0,0:|
        1,0,0:|
        1,0,1:0|0
        1,0,2:0,65|0,65
        1,0,3:0,65,127|0,65,127
        1,1,1:|
        1,1,2:65|65
        1,1,3:65,127|65,127
        1,2,2:|
        1,2,3:127|127
        1,3,3:|
        2,0,0:|
        2,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        2,0,2:162|162
        2,1,1:|
        2,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        2,2,2:|
        3,0,0:|
        3,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        3,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        3,0,3:8364|8364
        3,1,1:|
        3,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        3,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        3,2,2:|
        3,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        3,3,3:|
        4,0,0:|
        4,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        4,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        4,0,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 3
        4,0,4:55357,56832|55357,56832
        4,1,1:|
        4,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        4,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        4,1,4:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        4,2,2:|
        4,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        4,2,4:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        4,3,3:|
        4,3,4:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        4,4,4:|
        5,0,0:|
        5,0,1:97|97
        5,0,2:97,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,0,3:97,65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        5,0,4:97,65533|ERR:java.nio.charset.MalformedInputException:Input length = 3
        5,0,5:97,55357,56832|97,55357,56832
        5,0,6:97,55357,56832,98|97,55357,56832,98
        5,1,1:|
        5,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,1,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        5,1,4:65533|ERR:java.nio.charset.MalformedInputException:Input length = 3
        5,1,5:55357,56832|55357,56832
        5,1,6:55357,56832,98|55357,56832,98
        5,2,2:|
        5,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,2,4:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,2,5:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,2,6:65533,65533,65533,98|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,3,3:|
        5,3,4:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,3,5:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,3,6:65533,65533,98|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,4,4:|
        5,4,5:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,4,6:65533,98|ERR:java.nio.charset.MalformedInputException:Input length = 1
        5,5,5:|
        5,5,6:98|98
        5,6,6:|
        6,0,0:|
        6,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        6,0,2:65533,40|ERR:java.nio.charset.MalformedInputException:Input length = 1
        6,1,1:|
        6,1,2:40|40
        6,2,2:|
        7,0,0:|
        7,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        7,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        7,1,1:|
        7,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        7,2,2:|
        8,0,0:|
        8,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        8,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        8,0,3:65533,65|ERR:java.nio.charset.MalformedInputException:Input length = 2
        8,1,1:|
        8,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        8,1,3:65533,65|ERR:java.nio.charset.MalformedInputException:Input length = 1
        8,2,2:|
        8,2,3:65|65
        8,3,3:|
        9,0,0:|
        9,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        9,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        9,0,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 3
        9,1,1:|
        9,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        9,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        9,2,2:|
        9,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        9,3,3:|
        10,0,0:|
        10,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        10,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        10,0,3:65533,65|ERR:java.nio.charset.MalformedInputException:Input length = 2
        10,1,1:|
        10,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        10,1,3:65533,65|ERR:java.nio.charset.MalformedInputException:Input length = 1
        10,2,2:|
        10,2,3:65|65
        10,3,3:|
        11,0,0:|
        11,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        11,0,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 3
        11,0,4:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 3
        11,0,5:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 3
        11,0,6:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 3
        11,1,1:|
        11,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,1,4:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,1,5:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,1,6:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,2,2:|
        11,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,2,4:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,2,5:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,2,6:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,3,3:|
        11,3,4:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,3,5:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        11,3,6:65533|ERR:java.nio.charset.MalformedInputException:Input length = 3
        11,4,4:|
        11,4,5:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,4,6:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,5,5:|
        11,5,6:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        11,6,6:|
        12,0,0:|
        12,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        12,0,2:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        12,0,3:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        12,1,1:|
        12,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        12,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        12,2,2:|
        12,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        12,3,3:|
        13,0,0:|
        13,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,0,2:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,0,3:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,0,4:65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,1,1:|
        13,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,1,4:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,2,2:|
        13,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,2,4:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,3,3:|
        13,3,4:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        13,4,4:|
        14,0,0:|
        14,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,0,2:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,0,3:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,0,4:65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,1,1:|
        14,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,1,4:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,2,2:|
        14,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,2,4:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,3,3:|
        14,3,4:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        14,4,4:|
        15,0,0:|
        15,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,0,2:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,0,3:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,0,4:65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,1,1:|
        15,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,1,4:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,2,2:|
        15,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,2,4:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,3,3:|
        15,3,4:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        15,4,4:|
        16,0,0:|
        16,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,0,2:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,0,3:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,0,4:65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,1,1:|
        16,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,1,4:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,2,2:|
        16,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,2,4:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,3,3:|
        16,3,4:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        16,4,4:|
        17,0,0:|
        17,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        17,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        17,0,3:65279|65279
        17,0,4:65279,0|65279,0
        17,1,1:|
        17,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        17,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        17,1,4:65533,65533,0|ERR:java.nio.charset.MalformedInputException:Input length = 1
        17,2,2:|
        17,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        17,2,4:65533,0|ERR:java.nio.charset.MalformedInputException:Input length = 1
        17,3,3:|
        17,3,4:0|0
        17,4,4:|
        18,0,0:|
        18,0,1:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        18,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 2
        18,0,3:65535|65535
        18,1,1:|
        18,1,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        18,1,3:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        18,2,2:|
        18,2,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1
        18,3,3:|
        """ + "\n"
        if cinterop {
            // 29 intentionally different rows from the actual Native CInterop
            // bridge: Swift maximal-subpart replacement, fixed strict error
            // message, and strict-only initial BOM consumption.
            let overrides: [String: String] = [
            "3,0,2": "3,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "4,0,2": "4,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "4,0,3": "4,0,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "5,0,3": "5,0,3:97,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "5,0,4": "5,0,4:97,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "5,1,3": "5,1,3:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "5,1,4": "5,1,4:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "7,0,2": "7,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "8,0,2": "8,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "8,0,3": "8,0,3:65533,65|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "9,0,2": "9,0,2:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "9,0,3": "9,0,3:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "10,0,2": "10,0,2:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "10,0,3": "10,0,3:65533,65533,65|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,0,2": "11,0,2:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,0,3": "11,0,3:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,0,4": "11,0,4:65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,0,5": "11,0,5:65533,65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,0,6": "11,0,6:65533,65533,65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,1,5": "11,1,5:65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,1,6": "11,1,6:65533,65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,2,5": "11,2,5:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,2,6": "11,2,6:65533,65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,3,5": "11,3,5:65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "11,3,6": "11,3,6:65533,65533,65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "17,0,2": "17,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            "17,0,3": "17,0,3:65279|",
            "17,0,4": "17,0,4:65279,0|0",
            "18,0,2": "18,0,2:65533|ERR:java.nio.charset.MalformedInputException:Input length = 1",
            ]
            let cinteropExpected = expected.split(separator: "\n").map { row in
                let key = String(row.prefix(while: { $0 != ":" }))
                return overrides[key] ?? String(row)
            }.joined(separator: "\n") + "\n"
            #expect(output.stdout == cinteropExpected)
        } else {
            #expect(output.stdout == expected)
        }
    }
}
