import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test
  func closeableFactoriesDispatchCapturedActionsRepeatedlyWithOriginalThrowable() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    let eventCount = SymbolID(rawValue: 81)
    let events = SymbolID(rawValue: 82)
    let failure = SymbolID(rawValue: 83)
    var declarations = [lastError, eventCount, events, failure].map {
      arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type)))
    }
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
    func literal(_ value: String, _ body: inout [KIRInstruction]) -> KIRExprID {
      let lit = KIRExprKind.stringLiteral(interner.intern(value))
      let id = arena.appendExpr(lit)
      body.append(.constValue(result: id, value: lit))
      return id
    }
    func fnRef(_ body: inout [KIRInstruction]) -> KIRExprID {
      let ref = arena.appendExpr(.unit)
      body.append(.constValue(result: ref, value: .symbolRef(SymbolID(rawValue: 90))))
      return ref
    }
    func param(_ n: Int) -> [KIRParameter] {
      (0..<n).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
    }
    let wrappers: [(String, String, Int, Bool)] = [
      ("rawAuto", "__kk_auto_closeable_create", 2, false),
      ("rawCloseable", "__kk_closeable_create", 2, false),
      ("rawClose", "$__kk_wasm_factory_close", 1, true), ("get", "kk_array_get_inbounds", 2, false),
      ("size", "kk_array_size", 1, false),
      ("is", "kk_op_is", 2, false), ("typeID", "kk_object_type_id", 1, false),
      ("message", "__kk_throwable_message", 1, false),
      ("len", "kk_string_length", 1, false), ("char", "kk_string_get", 2, false),
      ("reserveObject", "kk_object_new", 2, false),
    ]
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_auto_closeable_create", argumentCount: 2))
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_closeable_create", argumentCount: 2))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_closeable_create", argumentCount: 1))
    for (idx, w) in wrappers.enumerated() {
      let params = param(w.2)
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
    let names = [
      "kotlin.AutoCloseable", "java.lang.AutoCloseable", "kotlin.io.Closeable", "java.io.Closeable",
      "kotlin.IllegalStateException", "kotlin.Throwable",
    ]
    let ids = names.map { name -> Int64 in
      let h = Int64(bitPattern: StableFNV1a64.digest(name)) & ((Int64(1) << 55) - 1)
      return h == 0 ? 1 : h
    }
    for (i, id) in ids.enumerated() {
      function(Int32(40 + i), "type" + String(i), [], [.returnValue(int(id))])
    }
    for (i, name) in ["lastError", "count", "events", "failure"].enumerated() {
      let sym = [lastError, eventCount, events, failure][i]
      let out = arena.appendExpr(.unit)
      function(Int32(50 + i), name, [], [.loadGlobal(result: out, symbol: sym), .returnValue(out)])
    }
    var setup: [KIRInstruction] = []
    let arr = call("kk_array_new", [int(64)], &setup)
    setup.append(.storeGlobal(value: arr, symbol: events))
    setup.append(.storeGlobal(value: int(0), symbol: eventCount))
    let msg = literal("factory failure", &setup)
    let err = call("__kk_illegal_state_exception_new_message", [msg], &setup)
    setup.append(.storeGlobal(value: err, symbol: failure))
    setup.append(.returnValue(err))
    function(60, "setup", [], setup)
    let cparam = param(1)
    let closure = arena.appendExpr(.symbolRef(cparam[0].symbol))
    let count = arena.appendExpr(.unit)
    let log = arena.appendExpr(.unit)
    var cb: [KIRInstruction] = [
      .constValue(result: closure, value: .symbolRef(cparam[0].symbol)),
      .loadGlobal(result: count, symbol: eventCount), .loadGlobal(result: log, symbol: events),
    ]
    _ = call("kk_array_set", [log, count, closure], &cb)
    let next = call("kk_op_add", [count, int(1)], &cb)
    cb.append(.storeGlobal(value: next, symbol: eventCount))
    cb.append(.jumpIfEqual(lhs: closure, rhs: int(9), target: 10))
    cb.append(.returnUnit)
    cb.append(.label(10))
    let saved = arena.appendExpr(.unit)
    cb.append(.loadGlobal(result: saved, symbol: failure))
    cb.append(.rethrow(value: saved))
    function(90, "action", cparam, cb)
    for (i, mode) in ["auto", "closeable", "split", "wrapped"].enumerated() {
      let p = param(1)
      let arg = arena.appendExpr(.symbolRef(p[0].symbol))
      var body: [KIRInstruction] = [.constValue(result: arg, value: .symbolRef(p[0].symbol))]
      let ref = fnRef(&body)
      var f = ref
      var c = arg
      if mode == "split" || mode == "wrapped" {
        let box = call("kk_function_create_0", [ref, arg], &body)
        if mode == "split" {
          f = call("kk_function_value_fn_ptr", [box], &body)
          c = call("kk_function_value_closure_raw", [box], &body)
        } else {
          f = box
          c = int(0)
        }
      }
      let result = call(
        mode == "closeable" ? "__kk_closeable_create" : "__kk_auto_closeable_create", [f, c], &body)
      body.append(.returnValue(result))
      function(Int32(91 + i), mode, p, body)
    }
    for (i, id) in ids.prefix(4).enumerated() {
      let p = param(1)
      let arg = arena.appendExpr(.symbolRef(p[0].symbol))
      let result = arena.appendExpr(.unit)
      let thrown = arena.appendExpr(.unit)
      let body: [KIRInstruction] = [
        .constValue(result: arg, value: .symbolRef(p[0].symbol)),
        .storeGlobal(value: int(0), symbol: lastError),
        .virtualCall(
          symbol: nil, callee: interner.intern("close"), receiver: arg, arguments: [],
          result: result, canThrow: true, thrownResult: thrown,
          dispatch: .itableDynamic(interfaceTypeID: id, methodSlot: 0)),
        .storeGlobal(value: thrown, symbol: lastError), .returnValue(result),
      ]
      function(Int32(95 + i), "close" + String(i), p, body)
    }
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
        const check=(ok,msg)=>{if(!ok)throw Error(msg)};
        function text(s){let out=[];for(let i=0n;i<e.len(s);i++)out.push(Number(e.char(s,i)));return String.fromCharCode(...out)}
        function is(obj,t){return Boolean(e.is(obj,(t<<9n)|6n))}
        function close(obj,i){let r=e['close'+i](obj);check(r===0n&&e.lastError()===0n,'close failed')}
        e.setup();const a=e.auto(1n),b=e.closeable(2n),c=e.split(3n);
        check(a!==0n&&b!==0n&&c!==0n,'zero factory stub');
        console.log('lazy='+e.count());
        close(a,0);close(c,1);close(a,1);close(b,2);close(b,3);
        let log=[];const events=e.events();for(let i=0n;i<e.count();i++)log.push({1:'auto',2:'close',3:'second'}[Number(e.get(events,i))]);console.log(log.join(','));
        console.log('identity='+(a===a)+':'+(a===c)+':'+is(a,e.type2())+':'+is(b,e.type0()));
        check(is(a,e.type0())&&is(a,e.type1())&&!is(a,e.type3())&&is(b,e.type1())&&is(b,e.type2())&&is(b,e.type3()),'nominal aliases')
        const expected=e.setup(),f=e.auto(9n);
        for(let i=1;i<=2;i++){e.close0(f);const err=e.lastError();check(err!==0n&&e.typeID(err)===e.type4(),'typed failure');console.log('failure='+(err===expected)+':'+e.count()+':'+text(e.message(err)))}
        const g=e.closeable(4n);close(g,0);close(g,2);console.log('recovered='+e.count());
        const w=e.wrapped(5n);close(w,0);check(e.get(e.events(),4n)===5n,'wrapped action');
        const bad=e.rawAuto(0n,0n);check(e.lastError()===0n,'factory eagerly failed');e.close0(bad);const err=e.lastError();check(err!==0n&&text(e.message(err))==='Invalid function value','invalid action failure');
        for(const q of [0n,-9223372036854775808n,e.reserveObject(4n,42n)]){try{e.rawClose(q);throw Error('invalid carrier accepted')}catch(x){check(x instanceof WebAssembly.RuntimeError,'trap')}}
        try{e.close2(a);throw Error('AutoCloseable must not dispatch Closeable')}catch(x){check(x instanceof WebAssembly.RuntimeError,'interface trap')}
        """)
    let output = try #require(run)
    #expect(output.status == 0, Comment(rawValue: output.stderr))
    let expected = """
      lazy=0
      auto,second,auto,close,close
      identity=true:false:false:true
      failure=true:1:factory failure
      failure=true:2:factory failure
      recovered=4

      """
    #expect(output.stdout == expected)
  }
}
