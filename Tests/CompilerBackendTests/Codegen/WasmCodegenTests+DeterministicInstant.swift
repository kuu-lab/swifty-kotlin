@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func deterministicInstantBridgesWorkWithoutAHostClock() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        var declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        func call(
            _ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction],
            thrown: KIRExprID? = nil
        ) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(name), arguments: args, result: result,
                canThrow: thrown != nil, thrownResult: thrown
            ))
            return result
        }
        func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: id), name: name, params: params, body: body
            ))))
        }
        func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
        let wrappers: [(name: String, callee: String, arity: Int, canThrow: Bool)] = [
            ("seconds", "kk_instant_from_epoch_seconds", 2, false),
            ("millis", "kk_instant_from_epoch_millis", 1, false),
            ("epoch", "kk_instant_epoch_seconds", 1, false),
            ("nano", "kk_instant_nano_of_second", 1, false),
            ("compare", "kk_instant_compare", 2, false),
            ("past", "kk_instant_is_distant_past", 1, false),
            ("future", "kk_instant_is_distant_future", 1, false),
            ("typeID", "kk_object_type_id", 1, false),
            ("newObj", "kk_object_new", 2, false),
        ]
        for wrapper in wrappers.prefix(7) {
            #expect(WasmRuntimeHelpers.isEmittedHelperName(wrapper.callee, argumentCount: wrapper.arity))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(wrapper.callee, argumentCount: wrapper.arity - 1))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(wrapper.callee, argumentCount: wrapper.arity + 1))
        }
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
            let result = call(wrapper.callee, args, &body, thrown: thrown)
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
        let literal = KIRExprKind.stringLiteral(interner.intern("hello"))
        let value = arena.appendExpr(literal)
        function(21, "hello", [], [
            .constValue(result: value, value: literal), .returnValue(value),
        ])
        let hash = Int64(bitPattern: StableFNV1a64.digest("kotlin.time.Instant")) & ((Int64(1) << 55) - 1)
        function(23, "instantType", [], [.returnValue(int(hash == 0 ? 1 : hash))])
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let js = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        let wasi = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmWASI, diagnostics: nil
        )
        #expect(js.stubbedCallees.isEmpty)
        #expect(wasi.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let script = """
        const min=-31557014167219200n,max=31556889864403199n,dp=-3217862419200n,df=3093527980800n,lmin=-(1n<<63n),lmax=(1n<<63n)-1n;
        const inputs=[[0n,0n],[0n,-1n],[-1n,1000000000n],[2n,-1000000001n],[0n,lmin],[0n,lmax],[min,-1n],[min,0n],[min,999999999n],[max,999999999n],[max,1000000000n],[lmin,lmin],[lmax,lmax],[lmin,lmax],[dp-1n,999999999n],[dp,0n],[df-1n,999999999n],[df,0n]];
        const instants=inputs.map(([sec,nano])=>e.seconds(sec,nano));
        const millis=[lmin,-1001n,-1000n,-999n,-1n,0n,1n,999n,1000n,1001n,lmax].map(v=>e.millis(v));
        if([...instants,...millis].every(v=>v===0n))throw Error("all-zero-stubs");
        for(const x of [...instants,...millis]){
         if(!x || e.typeID(x)!==e.instantType())throw Error('invalid nominal Instant');
         console.log([e.epoch(x),e.nano(x),e.past(x)===1n,e.future(x)===1n].join(','));
        }
        for(const a of instants)for(const b of instants) console.log(String(e.compare(a,b)));
        for(const x of [0n,lmin,1n,e.hello(),e.newObj(4n,999n)]){
         for(const f of [()=>e.epoch(x),()=>e.nano(x),()=>e.past(x),()=>e.future(x),()=>e.compare(x,instants[0]),()=>e.compare(instants[0],x)]){
          let trapped=false;try{f()}catch(err){trapped=err instanceof WebAssembly.RuntimeError}
          if(!trapped)throw Error('invalid scalar/other nominal type did not trap');
         }
        }
        """
        let jsPrelude = """
        import fs from "node:fs";
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;

        """
        let wasiPrelude = """
        import fs from "node:fs";
        import {WASI} from "node:wasi";
        const binary=fs.readFileSync(process.argv[2]);
        if(WebAssembly.Module.imports(new WebAssembly.Module(binary)).some(i=>i.name==="clock_time_get"))
            throw Error("deterministic Instant must not require a host clock");
        const host=new WASI({version:"preview1",args:[],env:{}});
        const instance=(await WebAssembly.instantiate(binary,{wasi_snapshot_preview1:host.wasiImport})).instance;
        host.initialize(instance);
        const e=instance.exports;

        """
        // Component rows observed on official Kotlin 2.4.20. Compare only
        // normalized component ordering, not a subtraction that may overflow.
        let stockComponents = """
        0,0,false,false
        -1,999999999,false,false
        0,0,false,false
        0,999999999,false,false
        -9223372037,145224192,false,false
        9223372036,854775807,false,false
        -31557014167219200,0,true,false
        -31557014167219200,0,true,false
        -31557014167219200,999999999,true,false
        31556889864403199,999999999,false,true
        31556889864403199,999999999,false,true
        -31557014167219200,0,true,false
        31556889864403199,999999999,false,true
        -31557014167219200,0,true,false
        -3217862419201,999999999,true,false
        -3217862419200,0,false,false
        3093527980799,999999999,false,false
        3093527980800,0,false,true
        -9223372036854776,192000000,true,false
        -2,999000000,false,false
        -1,0,false,false
        -1,1000000,false,false
        -1,999000000,false,false
        0,0,false,false
        0,1000000,false,false
        0,999000000,false,false
        1,0,false,false
        1,1000000,false,false
        9223372036854775,807000000,false,true
        """
        let rows = stockComponents.split(separator: "\n").map(String.init)
        let fields = try rows.prefix(18).map { line -> (seconds: Int64, nanos: Int64) in
            let values = line.split(separator: ",")
            return (try #require(Int64(values[0])), try #require(Int64(values[1])))
        }
        var expected = rows
        for lhs in fields {
            for rhs in fields {
                expected.append(lhs.seconds != rhs.seconds
                    ? (lhs.seconds < rhs.seconds ? "-1" : "1")
                    : (lhs.nanos == rhs.nanos ? "0" : (lhs.nanos < rhs.nanos ? "-1" : "1")))
            }
        }
        for (bytes, prelude) in [(js.bytes, jsPrelude), (wasi.bytes, wasiPrelude)] {
            let output = try #require(runUnderNode(bytes, script: prelude + script))
            #expect(output.status == 0, Comment(rawValue: output.stderr))
            #expect(output.stdout == expected.joined(separator: "\n") + "\n")
        }
    }
}
