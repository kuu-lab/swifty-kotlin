import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test
  func readerWholeBufferBridgeDispatchesSourceOverrideAndPreservesThrowable() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    let count = SymbolID(rawValue: 81)
    let firstError = SymbolID(rawValue: 82)
    var declarations = [
      arena.appendDecl(.global(KIRGlobal(symbol: lastError, type: type))),
      arena.appendDecl(.global(KIRGlobal(symbol: count, type: type))),
      arena.appendDecl(.global(KIRGlobal(symbol: firstError, type: type))),
    ]
    func call(
      _ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction], thrown: KIRExprID? = nil
    ) -> KIRExprID {
      let result = arena.appendExpr(.unit)
      body.append(
        .call(
          callee: interner.intern(name), arguments: args, result: result, canThrow: thrown != nil,
          thrownResult: thrown))
      return result
    }
    func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
      declarations.append(
        arena.appendDecl(
          .function(
            makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
    }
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
      let result = call(w.1, args, &body, thrown: thrown)
      if let thrown { body.append(.storeGlobal(value: thrown, symbol: lastError)) }
      body.append(.returnValue(result))
      function(Int32(idx + 1), w.0, params, body)
    }
    let error = arena.appendExpr(.unit)
    function(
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
      function(Int32(60 + i), "type" + String(i), [], [.returnValue(int(h))])
    }
    let args = (0..<4).map { KIRParameter(symbol: SymbolID(rawValue: Int32(110 + $0)), type: type) }
    let refs = args.map { arena.appendExpr(.symbolRef($0.symbol)) }
    var callback: [KIRInstruction] = zip(refs, args).map {
      .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
    }
    let prev = arena.appendExpr(.unit)
    callback.append(.loadGlobal(result: prev, symbol: count))
    let next = call("kk_op_add", [prev, int(1)], &callback)
    callback.append(.storeGlobal(value: next, symbol: count))
    callback.append(.jumpIfEqual(lhs: refs[3], rhs: int(2), target: 10))
    callback.append(.jumpIfEqual(lhs: refs[3], rhs: int(0), target: 11))
    _ = call("kk_array_set", [refs[1], refs[2], int(55296)], &callback)
    callback.append(.returnValue(int(1)))
    callback.append(.label(10))
    let lit = KIRExprKind.stringLiteral(interner.intern("source failure"))
    let msg = arena.appendExpr(lit)
    callback.append(.constValue(result: msg, value: lit))
    let thrown = call("__kk_illegal_state_exception_new_message", [msg], &callback)
    callback.append(.storeGlobal(value: thrown, symbol: firstError))
    callback.append(.rethrow(value: thrown))
    callback.append(.label(11))
    callback.append(.returnValue(int(0)))
    function(90, "sourceRead", args, callback)
    var ctor: [KIRInstruction] = []
    _ = call("kk_type_register_super", [int(ids[1]), int(ids[0])], &ctor)
    let obj = call("kk_object_new", [int(2), int(ids[1])], &ctor)
    let funRef = arena.appendExpr(.unit)
    ctor.append(.constValue(result: funRef, value: .symbolRef(SymbolID(rawValue: 90))))
    _ = call("kk_object_register_vtable_method", [obj, int(0), funRef], &ctor)
    ctor.append(.returnValue(obj))
    function(91, "source", [], ctor)
    let countValue = arena.appendExpr(.unit)
    function(
      92, "calls", [], [.loadGlobal(result: countValue, symbol: count), .returnValue(countValue)])
    let errorValue = arena.appendExpr(.unit)
    function(
      93, "firstError", [],
      [.loadGlobal(result: errorValue, symbol: firstError), .returnValue(errorValue)])
    let module = KIRModule(
      files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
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
