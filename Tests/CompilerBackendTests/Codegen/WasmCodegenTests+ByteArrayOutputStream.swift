@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func inMemoryByteOutputStreamMaintainsSignedBytesSnapshotsAndCheckedRanges() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let lastError = SymbolID(rawValue: 80)
        let declarations = [arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type)))]
        var fixture = WasmRuntimeKIRFixture(
          arena: arena, type: type, interner: interner,
          initialDeclarations: declarations, buildWrapper: makeFunction)
        func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
        let wrappers: [(name: String, callee: String, arity: Int, canThrow: Bool)] = [
            ("defaultStream", "__kk_bytearray_output_stream_new_default", 0, false),
            ("stream", "__kk_bytearray_output_stream_new", 1, true),
            ("snapshot", "__kk_bytearray_output_stream_to_byte_array", 1, false),
            ("reset", "__kk_bytearray_output_stream_reset", 1, false),
            ("size", "__kk_bytearray_output_stream_size", 1, false),
            ("writeByte", "__kk_output_stream_write_byte", 2, true),
            ("writeBytes", "__kk_output_stream_write_bytes", 2, true),
            ("writeRange", "__kk_output_stream_write_range", 4, true),
            ("flush", "__kk_output_stream_flush", 1, true),
            ("close", "__kk_output_stream_close_throwing", 1, true),
            ("description", "__kk_bytearray_output_stream_to_string", 1, false),
            ("anyMember", "kk_any_member_to_string", 1, false),
            ("anyMemberChecked", "__kk_any_member_to_string_throwing", 1, true),
            ("anyInterpolation", "kk_any_to_string", 2, false),
            ("anyInterpolationChecked", "__kk_any_to_string_throwing", 2, true),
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
            ("list", "__kk_singleton_list_of", 1, false),
        ]
        for wrapper in wrappers.prefix(11) {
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
        let nominalIDs = [
            "java.io.ByteArrayOutputStream", "java.io.OutputStream", "kotlin.io.Closeable",
            "kotlin.ByteArray", "kotlin.IllegalArgumentException", "kotlin.IndexOutOfBoundsException",
            "kotlin.OutOfMemoryError",
        ].map { name in
            let hash = Int64(bitPattern: StableFNV1a64.digest(name)) & ((Int64(1) << 55) - 1)
            return hash == 0 ? 1 : hash
        }
        for (index, typeID) in nominalIDs.enumerated() {
            fixture.function(Int32(60 + index), "type" + String(index), [], [.returnValue(int(typeID))])
        }
        let virtuals: [(name: String, arity: Int, dispatch: KIRDispatchKind)] = [
            ("virtualDescription", 1, .vtable(slot: 0)),
            ("virtualWriteByte", 2, .vtable(slot: 1)),
            ("virtualWriteList", 2, .vtable(slot: 2)),
            ("virtualWriteBytes", 2, .vtable(slot: 3)),
            ("virtualWriteRange", 4, .vtable(slot: 4)),
            ("virtualFlush", 1, .vtable(slot: 5)),
            ("virtualClose", 1, .vtable(slot: 6)),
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
        function check(ok,msg){if(!ok)throw Error(msg)}
        function noError(){check(e.lastError()===0n,'unexpected throw')}
        function read(a){check(e.typeID(a)===e.type3(),'fresh nominal ByteArray');let vals=[];for(let i=0n;i<e.arraySize(a);i++)vals.push(Number(e.arrayGet(a,i)));return vals}
        function show(a){let v=read(a);console.log(v.length+":"+v.join(","))}
        function text(s){let vals=[];for(let i=0n;i<e.len(s);i++)vals.push(Number(e.get(s,i)));return String.fromCharCode(...vals)}
        function bytes(vals){let a=e.array(BigInt(vals.length));for(let i=0;i<vals.length;i++)e.arraySet(a,BigInt(i),BigInt(vals[i]));return e.tag(a,e.type3())}
        const descriptionStream=e.defaultStream();
        function describe(expected){
         check(text(e.description(descriptionStream))===expected,'direct description');noError();
         check(text(e.virtualDescription(descriptionStream))===expected,'virtual description');noError();
         check(text(e.anyMember(descriptionStream))===expected,'erased member description');noError();
         check(text(e.anyMemberChecked(descriptionStream))===expected,'checked erased member description');noError();
         check(text(e.anyInterpolation(descriptionStream,1n))===expected,'erased interpolation');noError();
         check(text(e.anyInterpolationChecked(descriptionStream,1n))===expected,'checked erased interpolation');noError();
        }
        describe('');
        for(const value of [65,195,169,0,240,159,152,128,226,130,65,255]){e.writeByte(descriptionStream,BigInt(value));noError()}
        describe(String.fromCharCode(65,233,0,55357,56832,65533,65,65533));
        e.reset(descriptionStream);describe('');e.writeByte(descriptionStream,90n);noError();describe('Z');
        let streams=[0n,1n,8n,32n].map(v=>e.stream(v));if(streams.every(v=>v===0n))throw Error('all-zero-stubs')
        for(const x of streams){
         check(e.typeID(x)===e.type0() && e.is(x,(e.type1()<<9n)|6n)===1n && e.is(x,(e.type2()<<9n)|6n)===1n,'nominal');
         show(e.snapshot(x));
         for(const v of [0n,127n,128n,255n,256n,-1n,-128n,2147483647n,-2147483648n]){e.virtualWriteByte(x,v);noError()}
         const src=bytes([1,-2,3,-4,5]);e.virtualWriteBytes(x,src);noError();
         e.virtualWriteRange(x,src,1n,3n);noError();show(e.snapshot(x));
         const snapshot=e.snapshot(x);e.arraySet(src,1n,99n);const copy=e.snapshot(x);e.arraySet(copy,0n,99n);
         e.virtualFlush(x);noError();e.interfaceClose(x);noError();e.virtualClose(x);noError();e.flush(x);noError();e.close(x);noError();
         e.writeByte(x,257n);noError();show(e.snapshot(x));show(snapshot);
         for(const [off,count] of [[-1n,1n],[1n,-1n],[4n,2n],[2147483647n,1n],[0n,2147483647n]]){
          e.writeRange(x,src,off,count);const err=e.lastError();check(err && e.typeID(err)===e.type5(),'range error');console.log(text(e.message(err)));
         }
         // Numeric Int input deliberately collides with an aligned live
         // flat String handle returned by the preceding range failure.
         e.writeRange(x,src,-1n,1n);
         const collision=e.message(e.lastError());
         check(collision>5n && collision<=2147483647n && (collision&7n)===0n,'test needs an aligned Int-valued string handle');
         const beforeCollision=read(e.snapshot(x)).join(',');
         for(const [off,count] of [[collision,0n],[0n,collision]]) {
          e.writeRange(x,src,off,count);
          const err=e.lastError();check(err && e.typeID(err)===e.type5(),'collision bounds type');
          check(text(e.message(err))===`Range [${off}, ${off} + ${count}) out of bounds for length 5`,'collision bounds message');
          check(read(e.snapshot(x)).join(',')===beforeCollision,'invalid collision write changed state');
         }
         show(e.snapshot(x));e.writeRange(x,src,5n,0n);noError();
         for(let i=0;i<40;i++){e.writeByte(x,42n);noError()}
         console.log(String(e.size(x)));
         e.reset(x);show(e.snapshot(x));e.writeByte(x,-1n);noError();show(e.snapshot(x));show(snapshot);
        }
        const d=e.defaultStream();e.writeBytes(d,bytes([0,1,-1]));noError();show(e.snapshot(d));
        for(const cap of [-1n,-2147483648n]){
         const result=e.stream(cap),err=e.lastError();check(result===0n && err && e.typeID(err)===e.type4(),'negative');console.log(text(e.message(err)));
        }
        const huge=e.stream(2147483647n),oom=e.lastError();check(huge===0n && oom && e.typeID(oom)===e.type6(),'OOM type');
        const before=read(e.snapshot(d)).join(',');
        // Slot 2 retains the existing rejection of an actual List box in
        // Wasm; unlike Native it is not a byte-array storage carrier.
        e.virtualWriteList(d,e.list(42n));const listErr=e.lastError();
        check(listErr && e.typeID(listErr)===e.type4(),'virtual List carrier rejection');
        check(read(e.snapshot(d)).join(',')===before,'virtual List rejection mutated bytes');
        e.writeBytes(d,e.reserveObject(4n,123n));const bad=e.lastError();check(bad && e.typeID(bad)===e.type4(),'non-byte buffer');check(read(e.snapshot(d)).join(',')===before,'invalid buffer mutated');
        for(const wrong of [0n,-(1n<<63n),bytes([1]),e.reserveObject(4n,999n)]){
         for(const invoke of [()=>e.snapshot(wrong),()=>e.writeByte(wrong,1n),()=>e.flush(wrong),()=>e.close(wrong),()=>e.description(wrong),()=>e.virtualDescription(wrong)]){
          let trapped=false;try{invoke()}catch(err){trapped=err instanceof WebAssembly.RuntimeError}
          check(trapped,'unsupported stream did not trap');
         }
        }
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Official Kotlin 2.4.20: repeated identical observations for the
        // four capacity hints, then the default and negative constructors.
        let oneStream = """
        0:
        17:0,127,-128,-1,0,-1,-128,-1,0,1,-2,3,-4,5,-2,3,-4
        18:0,127,-128,-1,0,-1,-128,-1,0,1,-2,3,-4,5,-2,3,-4,1
        17:0,127,-128,-1,0,-1,-128,-1,0,1,-2,3,-4,5,-2,3,-4
        Range [-1, -1 + 1) out of bounds for length 5
        Range [1, 1 + -1) out of bounds for length 5
        Range [4, 4 + 2) out of bounds for length 5
        Range [2147483647, 2147483647 + 1) out of bounds for length 5
        Range [0, 0 + 2147483647) out of bounds for length 5
        18:0,127,-128,-1,0,-1,-128,-1,0,1,-2,3,-4,5,-2,3,-4,1
        58
        0:
        1:-1
        17:0,127,-128,-1,0,-1,-128,-1,0,1,-2,3,-4,5,-2,3,-4

        """
        let stock = String(repeating: oneStream, count: 4) + """
        3:0,1,-1
        Negative initial size: -1
        Negative initial size: -2147483648

        """
        #expect(output.stdout == stock)
    }
}
