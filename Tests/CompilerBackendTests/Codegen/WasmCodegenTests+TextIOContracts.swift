import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test
    func charsetPrivateTagsAndCanonicalNames() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let tags = [
            "__kk_charset_utf_8",
            "__kk_charset_iso_8859_1",
            "__kk_charset_us_ascii",
            "__kk_charset_utf_16",
            "__kk_charset_utf_16be",
            "__kk_charset_utf_16le",
            "__kk_charset_utf_32",
            "__kk_charset_utf_32be",
            "__kk_charset_utf_32le",
        ]
        var declarations: [KIRDeclID] = []
        func add(_ index: Int, name: String, callee: String, arity: Int) {
            let params = (0..<arity).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
            }
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(callee), arguments: args,
                result: result, canThrow: false, thrownResult: nil
            ))
            body.append(.returnValue(result))
            declarations.append(arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 1)), name: name, params: params, body: body
            ))))
        }
        for (index, tag) in tags.enumerated() {
            #expect(WasmRuntimeHelpers.isEmittedHelperName(tag, argumentCount: 0))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(tag, argumentCount: 1))
            add(index, name: "tag\(index)", callee: tag, arity: 0)
        }
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_charset_name", argumentCount: 0))
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_charset_name", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_charset_name", argumentCount: 2))
        add(9, name: "name", callee: "__kk_charset_name", arity: 1)
        add(10, name: "length", callee: "kk_string_length", arity: 1)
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
        for(let i=0;i<9;i++){
         const tag=e["tag"+i](),h=e.name(tag);
         assert.notEqual(h,0n);
         assert.equal(tag,BigInt(i));
         const v=new DataView(e.memory.buffer),p=Number(h);
         const s=new TextDecoder("utf-8",{fatal:true}).decode(new Uint8Array(e.memory.buffer,Number(v.getBigInt64(p,true)),Number(v.getBigInt64(p+16,true))));
         console.log(i+":"+s+": "+e.length(h));
        }
        for(const bad of [-1n,9n,9223372036854775807n])assert.throws(()=>e.name(bad),WebAssembly.RuntimeError);
        """)
        #expect(run?.status == 0)
        #expect(run?.stdout == """
        0:UTF-8: 5
        1:ISO-8859-1: 10
        2:US-ASCII: 8
        3:UTF-16: 6
        4:UTF-16BE: 8
        5:UTF-16LE: 8
        6:UTF-32: 6
        7:UTF-32BE: 8
        8:UTF-32LE: 8

        """)
    }
}

extension WasmCodegenTests {
  @Test
  func readerWholeBufferBridgeDispatchesSourceOverrideAndPreservesThrowable() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    let count = SymbolID(rawValue: 81)
    let firstError = SymbolID(rawValue: 82)
    let declarations = [
      arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type))),
      arena.appendDecl(.global(KIRGlobal(symbol: count, type: type))),
      arena.appendDecl(.global(KIRGlobal(symbol: firstError, type: type))),
    ]
    var fixture = WasmRuntimeKIRFixture(
      arena: arena, type: type, interner: interner,
      initialDeclarations: declarations, buildWrapper: makeFunction)
    func int(_ n: Int64) -> KIRExprID { arena.appendExpr(.intLiteral(n)) }
    let wrappers: [(String, String, Int, Bool)] = [
      ("read", "__kk_reader_read", 2, true),
      ("readRange", "__kk_reader_read_range", 4, true),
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
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_reader_read", argumentCount: 2))
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_reader_read_range", argumentCount: 4))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_reader_read", argumentCount: 3))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_reader_read_range", argumentCount: 3))
    for (idx, w) in wrappers.enumerated() {
      let params = (0..<w.2).map {
        KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
      }
      let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(args, params).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      body.append(.storeGlobal(value: int(0), symbol: lastError))
      let thrown = w.3 ? arena.appendExpr(.unit) : nil
      let result = fixture.call(w.1, args, &body, thrown: thrown)
      if let thrown { body.append(.storeGlobal(value: thrown, symbol: lastError)) }
      body.append(.returnValue(result))
      fixture.function(Int32(idx + 1), w.0, params, body)
    }
    let error = arena.appendExpr(.unit)
    fixture.function(
      40, "lastError", [], [.loadGlobal(result: error, symbol: lastError), .returnValue(error)])
    let names = [
      "java.io.Reader", "example.Source", "kotlin.CharArray", "kotlin.IllegalArgumentException",
      "kotlin.IndexOutOfBoundsException", "kotlin.IllegalStateException",
    ]
    let ids = names.map { name -> Int64 in
      let h = Int64(bitPattern: StableFNV1a64.digest(name)) & ((Int64(1) << 55) - 1)
      return h == 0 ? 1 : h
    }
    for (i, h) in ids.enumerated() {
      fixture.function(Int32(60 + i), "type" + String(i), [], [.returnValue(int(h))])
    }
    let args = (0..<4).map { KIRParameter(symbol: SymbolID(rawValue: Int32(110 + $0)), type: type) }
    let refs = args.map { arena.appendExpr(.symbolRef($0.symbol)) }
    var callback: [KIRInstruction] = zip(refs, args).map {
      .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
    }
    let prev = arena.appendExpr(.unit)
    callback.append(.loadGlobal(result: prev, symbol: count))
    let next = fixture.call("kk_op_add", [prev, int(1)], &callback)
    callback.append(.storeGlobal(value: next, symbol: count))
    callback.append(.jumpIfEqual(lhs: refs[3], rhs: int(2), target: 10))
    callback.append(.jumpIfEqual(lhs: refs[3], rhs: int(0), target: 11))
    _ = fixture.call("kk_array_set", [refs[1], refs[2], int(55296)], &callback)
    callback.append(.returnValue(int(1)))
    callback.append(.label(10))
    let lit = KIRExprKind.stringLiteral(interner.intern("source failure"))
    let msg = arena.appendExpr(lit)
    callback.append(.constValue(result: msg, value: lit))
    let thrown = fixture.call("__kk_illegal_state_exception_new_message", [msg], &callback)
    callback.append(.storeGlobal(value: thrown, symbol: firstError))
    callback.append(.rethrow(value: thrown))
    callback.append(.label(11))
    callback.append(.returnValue(int(0)))
    fixture.function(90, "sourceRead", args, callback)
    var ctor: [KIRInstruction] = []
    _ = fixture.call("__kk_type_register_super", [int(ids[1]), int(ids[0])], &ctor)
    let obj = fixture.call("kk_object_new", [int(2), int(ids[1])], &ctor)
    let funRef = arena.appendExpr(.unit)
    ctor.append(.constValue(result: funRef, value: .symbolRef(SymbolID(rawValue: 90))))
    _ = fixture.call("__kk_object_register_vtable_method", [obj, int(0), funRef], &ctor)
    ctor.append(.returnValue(obj))
    fixture.function(91, "source", [], ctor)
    let countValue = arena.appendExpr(.unit)
    fixture.function(
      92, "calls", [], [.loadGlobal(result: countValue, symbol: count), .returnValue(countValue)])
    let errorValue = arena.appendExpr(.unit)
    fixture.function(
      93, "firstError", [],
      [.loadGlobal(result: errorValue, symbol: firstError), .returnValue(errorValue)])
    let module = KIRModule(
      files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    guard nodePath() != nil else { return }
    let run = try runUnderNode(
      emission.bytes,
      script: """
        import fs from 'node:fs';
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        function check(ok,msg){if(!ok)throw Error(msg)}
        function chars(n){let a=e.array(BigInt(n));for(let i=0;i<n;i++)e.arraySet(a,BigInt(i),122n);return e.tag(a,e.type2())}
        function values(a){let vals=[];for(let i=0n;i<e.arraySize(a);i++)vals.push(Number(e.arrayGet(a,i)));return vals.join(',')}
        function text(s){let vals=[];for(let i=0n;i<e.len(s);i++)vals.push(Number(e.get(s,i)));return String.fromCharCode(...vals)}
        let r=e.source(),b=chars(4);
        check(e.is(r,(e.type0()<<9n)|6n)===1n,'nominal Reader');
        const n=e.read(r,b);check(n!==0n || e.calls()!==0n,'zero stub');
        check(e.lastError()===0n,'whole unexpected throw');console.log('whole='+n+':'+values(b)+':'+e.calls());
        const p=e.readRange(r,b,2n,1n);check(e.lastError()===0n,'range unexpected throw');console.log('range='+p+':'+values(b)+':'+e.calls());
        const z=e.read(r,chars(0));check(e.lastError()===0n,'zero unexpected throw');console.log('empty='+z+':'+e.calls());
        const f=e.read(r,chars(2)),err=e.lastError();check(f===-1n&&err!==0n&&err===e.firstError()&&e.typeID(err)===e.type5(),'exact error object');console.log(text(e.message(err))+':'+e.calls());
        for(const [off,len] of [[-1n,0n],[0n,-1n],[5n,0n],[2n,3n]]){let before=e.calls();let result=e.readRange(r,b,off,len),x=e.lastError();check(result===-1n&&x!==0n&&e.typeID(x)===e.type4()&&e.calls()===before,'range check before virtual');check(text(e.message(x))===`offset=${off} length=${len} size=4`,'exact bounds message')}
        // A live concatenated message can have the same aligned word as
        // an invalid numeric Int offset/length. Formatting must stay numeric.
        e.readRange(r,b,-1n,0n);
        const collision=e.message(e.lastError());
        check(collision>4n && collision<=2147483647n && (collision&7n)===0n,'test needs an aligned Int-valued string handle');
        const beforeCollision=values(b), callsBeforeCollision=e.calls();
        for(const [off,len] of [[collision,0n],[0n,collision]]) {
          const result=e.readRange(r,b,off,len), error=e.lastError();
          check(result===-1n && error!==0n && e.typeID(error)===e.type4(),'collision range type');
          check(text(e.message(error))===`offset=${off} length=${len} size=4`,'collision bounds message');
          check(values(b)===beforeCollision && e.calls()===callsBeforeCollision,'collision bounds changed buffer or invoked source');
        }
        let wrong=e.reserveObject(2n,e.type1()),other=e.reserveObject(2n,42n);for(const obj of [wrong,other,0n,-9223372036854775808n]){try{e.read(obj,b);throw Error('invalid reader accepted')}catch(x){check(x instanceof WebAssembly.RuntimeError,'missing slot or non-Reader trap')}}
        const malformed=e.reserveObject(2n,44n);let v=e.read(r,malformed),x=e.lastError();check(v===-1n&&x!==0n&&e.typeID(x)===e.type3(),'invalid buffer');
        """)
    let output = try #require(run)
    #expect(output.status == 0, Comment(rawValue: output.stderr))
    let expected = """
      whole=1:55296,122,122,122:1
      range=1:55296,122,55296,122:2
      empty=0:3
      source failure:4

      """
    #expect(output.stdout == expected)
  }
}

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
            ("virtualWriteRange", 4, .vtable(slot: 3)),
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
        for (const writeRange of [e.writeRange, e.virtualWriteRange]) {
         const r=e.defaultWriter(), units=[65n,55357n,56835n,55296n,66n], a=e.array(5n);
         units.forEach((unit,i)=>e.arraySet(a,BigInt(i),unit));
         writeRange(r,a,1n,3n);noError();
         check(read(e.render(r)).join(',')==='55357,56835,55296','range UTF16');
         writeRange(r,a,5n,0n);noError();
         for(const [off,len] of [[-1n,1n],[0n,-1n],[5n,1n],[2147483647n,1n],[0n,2147483647n]]){
          writeRange(r,a,off,len);let err=e.lastError();
          check(err && e.typeID(err)===e.type5(),'range bounds type');
          check(read(e.render(r)).join(',')==='55357,56835,55296','invalid range changed text');
         }
         e.close(r);noError();writeRange(r,a,4n,1n);noError();
         check(read(e.render(r)).join(',')==='55357,56835,55296,66','closed StringWriter still writes');
        }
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
