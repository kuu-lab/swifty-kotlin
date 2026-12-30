@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func inMemoryStringWriterMaintainsUTF16AndSnapshotsAcrossGrowthAndClose() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        let declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        var fixture = WasmRuntimeKIRFixture(
          arena: arena, type: type, interner: interner,
          initialDeclarations: declarations, buildWrapper: makeFunction)
        func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
        let wrappers: [(name: String, callee: String, arity: Int, canThrow: Bool)] = [
            ("defaultWriter", "__kk_string_writer_new_default", 0, false),
            ("writer", "__kk_string_writer_new", 1, true),
            ("render", "__kk_string_writer_to_string", 1, false),
            ("write", "__kk_buffered_writer_write", 2, true),
            ("writeRange", "__kk_buffered_writer_write_range", 4, true),
            ("flush", "__kk_buffered_writer_flush", 1, true),
            ("close", "__kk_buffered_writer_close_throwing", 1, true),
            ("char", "__kk_wasm_char_to_string", 1, false),
            ("len", "kk_string_length", 1, false),
            ("get", "kk_string_get", 2, false),
            ("typeID", "kk_object_type_id", 1, false),
            ("message", "__kk_throwable_message", 1, false),
            ("anyToString", "kk_any_to_string", 2, false),
            ("is", "kk_op_is", 2, false),
            ("reserveObject", "kk_object_new", 2, false),
            ("array", "kk_array_new", 1, false),
            ("arraySet", "kk_array_set", 3, false),
        ]
        for wrapper in wrappers.prefix(7) {
            #expect(WasmRuntimeHelpers.isEmittedHelperName(wrapper.callee, argumentCount: wrapper.arity))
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
            let result = fixture.call(wrapper.callee, args, &body, thrown: thrown)
            if let thrown {
                body.append(.storeGlobal(value: thrown, symbol: lastError))
            }
            body.append(.returnValue(result))
            fixture.function(Int32(index + 1), wrapper.name, params, body)
        }
        let error = arena.appendExpr(.unit)
        fixture.function(40, "lastError", [], [.loadGlobal(result: error, symbol: lastError), .returnValue(error)])
        for (index, text) in ["A", "界", "\0Z", "xy", "z"].enumerated() {
            let literal = KIRExprKind.stringLiteral(interner.intern(text)), value = arena.appendExpr(literal)
            fixture.function(Int32(50 + index), "literal" + String(index), [], [
                .constValue(result: value, value: literal), .returnValue(value),
            ])
        }
        let types = [
            "java.io.StringWriter", "java.io.Writer", "kotlin.io.Closeable",
            "kotlin.IllegalArgumentException", "kotlin.OutOfMemoryError", "kotlin.IndexOutOfBoundsException",
        ].map { name in
            let hash = Int64(bitPattern: StableFNV1a64.digest(name)) & ((Int64(1) << 55) - 1)
            return hash == 0 ? 1 : hash
        }
        for (index, typeID) in types.enumerated() {
            fixture.function(Int32(60 + index), "type" + String(index), [], [.returnValue(int(typeID))])
        }
        let virtuals: [(name: String, arity: Int, dispatch: KIRDispatchKind)] = [
            ("virtualWrite", 2, .vtable(slot: 0)),
            ("virtualFlush", 1, .vtable(slot: 1)),
            ("virtualClose", 1, .vtable(slot: 2)),
            ("interfaceClose", 1, .itableDynamic(interfaceTypeID: types[2], methodSlot: 0)),
        ]
        for (index, method) in virtuals.enumerated() {
            let params = (0..<method.arity).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
            }
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            body.append(.storeGlobal(value: int(0), symbol: lastError))
            let result = arena.appendExpr(.unit), thrown = arena.appendExpr(.unit)
            body.append(.virtualCall(
                symbol: nil, callee: interner.intern(method.name), receiver: args[0],
                arguments: Array(args.dropFirst()), result: result, canThrow: true,
                thrownResult: thrown, dispatch: method.dispatch
            ))
            body.append(.storeGlobal(value: thrown, symbol: lastError))
            body.append(.returnValue(result))
            fixture.function(Int32(70 + index), method.name, params, body)
        }
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena
        )
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import fs from 'node:fs';
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        function read(s){let values=[];for(let j=0n;j<e.len(s);j++)values.push(Number(e.get(s,j)));return values}
        function show(s){const values=read(s);console.log(values.length+":"+values.join(","))}
        function text(s){return String.fromCharCode(...read(s))}
        function check(ok,msg){if(!ok)throw Error(msg)}
        function noError(){check(e.lastError()===0n,'unexpected throw')}
        let writers=[0n,1n,16n,64n].map(v=>e.writer(v));if(writers.every(v=>v===0n))throw Error('all-zero-stubs')
        for(const w of writers){
         check(e.typeID(w)===e.type0() && e.is(w,(e.type1()<<9n)|6n)===1n && e.is(w,(e.type2()<<9n)|6n)===1n,'nominal')
         show(e.render(w));
         e.virtualWrite(w,e.literal0());noError();
         e.write(w,e.char(55357n));noError();show(e.render(w));
         let snapshot=e.render(w);
         e.write(w,e.char(56835n));noError();
         e.write(w,e.literal1());noError();show(e.render(w));show(snapshot);
         e.virtualFlush(w);noError();e.interfaceClose(w);noError();
         e.virtualClose(w);noError();e.close(w);noError();e.flush(w);noError();
         e.write(w,e.literal2());noError();show(e.render(w));
         for(let i=0;i<100;i++) {e.write(w,e.literal3());noError()}
         show(e.render(w));
         check(text(e.render(w))===text(e.anyToString(w,1n)),'Any.toString dispatch');
        }
        const w=e.defaultWriter();check(e.typeID(w)===e.type0(),'default nominal');
        e.write(w,e.literal4());noError();show(e.render(w));
        const r=e.defaultWriter(), units=[65n,55357n,56835n,55296n,66n], a=e.array(5n);
        units.forEach((unit,i)=>e.arraySet(a,BigInt(i),unit));
        e.writeRange(r,a,1n,3n);noError();
        check(read(e.render(r)).join(',')==='55357,56835,55296','range UTF16');
        e.writeRange(r,a,5n,0n);noError();
        for(const [off,len] of [[-1n,1n],[0n,-1n],[5n,1n],[2147483647n,1n],[0n,2147483647n]]){
         e.writeRange(r,a,off,len);let err=e.lastError();
         check(err && e.typeID(err)===e.type5(),'range bounds type');
         check(read(e.render(r)).join(',')==='55357,56835,55296','invalid range changed text');
        }
        e.close(r);noError();e.writeRange(r,a,4n,1n);noError();
        check(read(e.render(r)).join(',')==='55357,56835,55296,66','closed StringWriter still writes');
        for(const cap of [-1n,-2147483648n]){
         const result=e.writer(cap),err=e.lastError();
         check(result===0n && err && e.typeID(err)===e.type3(),'negative error');
         console.log(text(e.message(err)));
        }
        // Wasm addressability failure must not allocate or return a fake handle.
        const huge=e.writer(2147483647n),oom=e.lastError();
        check(huge===0n && oom && e.typeID(oom)===e.type4(),'OOM type');
        for(const wrong of [0n,-(1n<<63n),e.literal0(),e.reserveObject(4n,999n)]){
         for(const invoke of [()=>e.render(wrong),()=>e.write(wrong,e.literal0()),()=>e.flush(wrong),()=>e.close(wrong)]){
          let trapped=false;try{invoke()}catch(err){trapped=err instanceof WebAssembly.RuntimeError}
          check(trapped,'unsupported writer did not trap');
         }
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        let grown = "206:65,55357,56835,30028,0,90" + String(repeating: ",120,121", count: 100)
        let oneWriter = [
            "0:", "2:65,55357", "4:65,55357,56835,30028", "2:65,55357",
            "6:65,55357,56835,30028,0,90", grown,
        ]
        let stock = Array(repeating: oneWriter, count: 4).flatMap { $0 }
            + ["1:122", "Negative buffer size", "Negative buffer size"]
        #expect(output.stdout == stock.joined(separator: "\n") + "\n")
    }
}
