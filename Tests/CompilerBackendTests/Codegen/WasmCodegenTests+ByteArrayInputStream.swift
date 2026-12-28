@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func inMemoryByteInputStreamMaintainsBackedBytesMarksAndCheckedRanges() throws {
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
            ("stream", "__kk_bytearrayinputstream_new", 1, true),
            ("extensionStream", "__kk_bytearray_inputStream", 1, true),
            ("rangeStream", "__kk_bytearray_inputStream_range", 3, true),
            ("read", "__kk_input_stream_read", 1, true),
            ("available", "__kk_input_stream_available_throwing", 1, true),
            ("skip", "__kk_input_stream_skip", 2, true),
            ("readBytes", "__kk_input_stream_read_bytes", 2, true),
            ("readRange", "__kk_input_stream_read_range", 4, true),
            ("readAll", "__kk_input_stream_readAllBytes", 1, true),
            ("mark", "__kk_input_stream_mark", 2, false),
            ("reset", "__kk_input_stream_reset", 1, true),
            ("supported", "__kk_input_stream_mark_supported", 1, false),
            ("close", "__kk_input_stream_close_throwing", 1, true),
            ("array", "kk_array_new", 1, false),
            ("arraySet", "kk_array_set", 3, false),
            ("arrayGet", "kk_array_get_inbounds", 2, false),
            ("arraySize", "kk_array_size", 1, false),
            ("tag", "kk_array_tag_type", 2, false),
            ("len", "kk_string_length", 1, false),
            ("get", "kk_string_get", 2, false),
            ("typeID", "kk_object_type_id", 1, false),
            ("message", "__kk_throwable_message", 1, false),
            ("is", "kk_op_is", 2, false),
            ("reserveObject", "kk_object_new", 2, false),
        ]
        for wrapper in wrappers.prefix(13) {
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
            let result = call(wrapper.callee, args, &body, thrown: thrown)
            if let thrown {
                body.append(.storeGlobal(value: thrown, symbol: lastError))
            }
            body.append(.returnValue(result))
            function(Int32(index + 1), wrapper.name, params, body)
        }
        let error = arena.appendExpr(.unit)
        function(40, "lastError", [], [.loadGlobal(result: error, symbol: lastError), .returnValue(error)])
        let nominalIDs = [
            "java.io.ByteArrayInputStream", "java.io.InputStream", "kotlin.io.Closeable",
            "kotlin.ByteArray", "kotlin.IllegalArgumentException", "kotlin.IndexOutOfBoundsException",
            "kotlin.OutOfMemoryError",
        ].map { name in
            let hash = Int64(bitPattern: StableFNV1a64.digest(name)) & ((Int64(1) << 55) - 1)
            return hash == 0 ? 1 : hash
        }
        for (index, typeID) in nominalIDs.enumerated() {
            function(Int32(60 + index), "type" + String(index), [], [.returnValue(int(typeID))])
        }
        let virtuals: [(name: String, arity: Int, dispatch: KIRDispatchKind)] = [
            ("virtualRead", 1, .vtable(slot: 1)),
            ("virtualAvailable", 1, .vtable(slot: 2)),
            ("virtualSkip", 2, .vtable(slot: 3)),
            ("virtualReadBytes", 2, .vtable(slot: 5)),
            ("virtualReadRange", 4, .vtable(slot: 6)),
            ("interfaceClose", 1, .itableDynamic(interfaceTypeID: nominalIDs[2], methodSlot: 0)),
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
            function(Int32(70 + index), method.name, params, body)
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
        import fs from 'node:fs';
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        function check(ok,msg){if(!ok)throw Error(msg)}
        function noError(){check(e.lastError()===0n,'unexpected throw')}
        function bytes(vals){let a=e.array(BigInt(vals.length));for(let i=0;i<vals.length;i++)e.arraySet(a,BigInt(i),BigInt(vals[i]));return e.tag(a,e.type3())}
        function values(a){check(e.typeID(a)===e.type3(),'nominal');let vals=[];for(let i=0n;i<e.arraySize(a);i++)vals.push(Number(e.arrayGet(a,i)));return vals.join(',')}
        function text(s){let vals=[];for(let i=0n;i<e.len(s);i++)vals.push(Number(e.get(s,i)));return String.fromCharCode(...vals)}
        const a=bytes([-128,-1,0,1,127]),s=e.stream(a);
        check(s!==0n,'zero stub')
        noError();check(e.typeID(s)===e.type0() && e.is(s,(e.type1()<<9n)|6n)===1n && e.is(s,(e.type2()<<9n)|6n)===1n,'stream nominal');
        console.log('available='+e.virtualAvailable(s)+':'+Boolean(e.supported(s)));
        e.arraySet(a,0n,-2n);
        console.log('first='+e.virtualRead(s)+':'+e.available(s));
        e.mark(s,0n);console.log('skip='+e.virtualSkip(s,2n)+':'+e.available(s));e.reset(s);
        console.log('reset='+e.read(s)+':'+e.available(s));
        const b=bytes([-10,-10,-10,-10,-10]);
        const r=e.virtualReadRange(s,b,1n,2n);noError();console.log('range='+r+':'+values(b));
        e.interfaceClose(s);noError();console.log('close='+e.read(s)+':'+e.read(s));
        console.log('eof='+e.readRange(s,b,0n,0n)+':'+e.virtualReadBytes(s,b)+':'+e.available(s));
        for(const [off,n] of [[-1n,0n],[0n,-1n],[6n,0n],[1n,5n],[2147483647n,1n]]) {
         e.readRange(s,b,off,n);const err=e.lastError();check(err && e.typeID(err)===e.type5(),'bounds type');console.log('IndexOutOfBoundsException:'+text(e.message(err)));
        }
        // A live concatenated exception message is a heap String. Treat
        // its numeric handle as an invalid Int offset/length, not as text.
        e.readRange(s,b,-1n,0n);
        const collision=e.message(e.lastError());
        check(collision>5n && collision<=2147483647n && (collision&7n)===0n,'test needs an aligned Int-valued string handle');
        const original=values(b);
        for(const [off,n] of [[collision,0n],[0n,collision]]) {
         e.readRange(s,b,off,n);
         let err=e.lastError();check(err && e.typeID(err)===e.type5(),'collision read bounds type');
         check(text(e.message(err))===`Range [${off}, ${off} + ${n}) out of bounds for length 5`,'collision read bounds message');
         check(values(b)===original && e.available(s)===0n,'invalid collision read changed state');
         e.rangeStream(a,off,n);
         err=e.lastError();check(err && e.typeID(err)===e.type5(),'collision constructor bounds type');
         check(text(e.message(err))===`offset=${off} length=${n} size=5`,'collision constructor bounds message');
        }
        const t=e.rangeStream(a,1n,3n);noError();console.log('rangeinit='+e.available(t)+':'+e.read(t));
        e.reset(t);console.log('initialmark='+e.read(t));
        e.mark(t,-5n);console.log('skipnegative='+e.skip(t,-9223372036854775808n)+':'+e.available(t));
        console.log('skipmax='+e.skip(t,9223372036854775807n)+':'+e.read(t));
        e.reset(t);const v=e.readAll(t);noError();console.log('remaining='+values(v)+':'+e.available(t));
        e.arraySet(v,0n,99n);e.reset(t);console.log('snapshot='+e.read(t));
        const empty=bytes([]);console.log('empty='+e.readBytes(e.stream(empty),empty));
        const q=bytes([1,2,3,4]);const z=e.extensionStream(q);check(e.readRange(z,q,1n,3n)===3n && values(q)==='1,1,2,3','overlap copy');check(e.read(z)===3n,'backed array contents after overlap');
        const x=e.rangeStream(a,1n,3n);check(e.readRange(x,b,0n,0n)===0n&&e.available(x)===3n,'zero before EOF');
        e.close(x);noError();check(e.read(x)===255n,'explicit close no-op');
        const er=e.readAll(e.stream(empty));noError();check(values(er)==='','empty readAll');
        for(const bad of [0n,-1n,9223372036854775807n,s,b]){if(bad===s)continue;for(const f of [e.read,e.available,e.reset,e.supported,e.close]){try{f(bad);throw Error('accepted invalid stream')}catch(err){check(err instanceof WebAssembly.RuntimeError,'trap expected')}}}
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Official Kotlin 2.4.20 / JDK21, captured from the corresponding in-memory stream operations.
        let stock = """
        available=5:true
        first=254:4
        skip=2:2
        reset=255:3
        range=2:-10,0,1,-10,-10
        close=127:-1
        eof=-1:-1:0
        IndexOutOfBoundsException:Range [-1, -1 + 0) out of bounds for length 5
        IndexOutOfBoundsException:Range [0, 0 + -1) out of bounds for length 5
        IndexOutOfBoundsException:Range [6, 6 + 0) out of bounds for length 5
        IndexOutOfBoundsException:Range [1, 1 + 5) out of bounds for length 5
        IndexOutOfBoundsException:Range [2147483647, 2147483647 + 1) out of bounds for length 5
        rangeinit=3:255
        initialmark=255
        skipnegative=0:2
        skipmax=2:-1
        remaining=0,1:0
        snapshot=0
        empty=-1

        """
        #expect(output.stdout == stock)
    }
}
