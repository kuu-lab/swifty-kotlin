import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kClassObjectInstanceCallsRegisteredInitializerAndPropagatesThrowable() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    let calls = SymbolID(rawValue: 81)
    let initialized = SymbolID(rawValue: 82)
    let failure = SymbolID(rawValue: 83)
    var declarations = [lastError, calls, initialized, failure].map {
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
    func param(_ n: Int) -> [KIRParameter] {
      (0..<n).map { KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type) }
    }
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_object_instance", argumentCount: 1))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_object_instance", argumentCount: 2))
    let wrappers: [(String, String, Int, Bool)] = [
      ("get", "__kk_kclass_object_instance", 1, true), ("create", "__kk_kclass_create", 2, false),
      ("register", "__kk_kclass_register_object", 3, false),
      ("badRegister", "__kk_kclass_register_object", 2, false),
      ("nested", "__kk_kclass_register_nested_class", 3, false),
      ("object", "kk_object_new", 2, false),
    ]
    for (i, w) in wrappers.enumerated() {
      let p = param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var b: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let thrown = w.3 ? arena.appendExpr(.unit) : nil
      let result = call(w.1, a, &b, thrown: thrown)
      if let thrown { b.append(.storeGlobal(value: thrown, symbol: lastError)) }
      b.append(.returnValue(result))
      function(Int32(i + 1), w.0, p, b)
    }
    for (i, symbol) in [lastError, calls, initialized, failure].enumerated() {
      let v = arena.appendExpr(.unit)
      function(
        Int32(30 + i), ["lastError", "calls", "initialized", "failure"][i], [],
        [.loadGlobal(result: v, symbol: symbol), .returnValue(v)])
    }
    let prev = arena.appendExpr(.unit)
    let flag = arena.appendExpr(.unit)
    var success: [KIRInstruction] = [.loadGlobal(result: prev, symbol: calls)]
    let next = call("kk_op_add", [prev, int(1)], &success)
    success.append(.storeGlobal(value: next, symbol: calls))
    success.append(.loadGlobal(result: flag, symbol: initialized))
    success.append(.jumpIfEqual(lhs: flag, rhs: int(1), target: 9))
    success.append(.storeGlobal(value: int(1), symbol: initialized))
    success.append(.label(9))
    success.append(.returnUnit)
    function(90, "ensureInit", [], success)
    let saved = arena.appendExpr(.unit)
    function(
      91, "failedInit", [], [.loadGlobal(result: saved, symbol: failure), .rethrow(value: saved)])
    for (i, name) in ["successSlot", "failureSlot"].enumerated() {
      let v = arena.appendExpr(.unit)
      function(
        Int32(92 + i), name, [],
        [
          .constValue(result: v, value: .symbolRef(SymbolID(rawValue: Int32(90 + i)))),
          .returnValue(v),
        ])
    }
    var setup: [KIRInstruction] = []
    let lit = KIRExprKind.stringLiteral(interner.intern("initializer failed"))
    let msg = arena.appendExpr(lit)
    setup.append(.constValue(result: msg, value: lit))
    let err = call("__kk_illegal_state_exception_new_message", [msg], &setup)
    setup.append(.storeGlobal(value: err, symbol: failure))
    setup.append(.returnValue(err))
    function(94, "setup", [], setup)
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
        const nil=-9223372036854775808n;
        const token=100n*512n+6n,other=101n*512n+6n,fail=102n*512n+6n;
        const k=e.create(token,0n),missing=e.create(other,0n),f=e.create(fail,0n);
        const obj=e.object(2n,700n),otherObj=e.object(2n,701n);
        const success=e.successSlot(),failure=e.failureSlot();check(success!==0n&&failure!==0n,'real table refs');
        e.register(token,obj,success);e.nested(token,other,0n);e.badRegister(token,otherObj);
        console.log('before:'+e.initialized());
        const first=e.get(k);console.log('first:'+(first===obj)+':'+e.initialized());
        const second=e.get(k);console.log('second:'+(second===first)+':'+e.initialized());
        console.log('absent:'+(e.get(missing)===nil));
        check(first!==0n,"zero objectInstance stub");
        check(e.calls()===2n&&e.lastError()===0n,'ensure-init called for each query, no throw, initializer idempotent');
        const err=e.setup();e.register(fail,otherObj,failure);
        check(e.get(f)===nil && e.lastError()===err,'exact thrown identity');
        check(e.get(k)===obj && e.lastError()===0n,'success recovers exception channel');
        e.register(token,otherObj,0n);const c=e.calls();check(e.get(k)===otherObj && e.calls()===c && e.lastError()===0n,'latest registration/no init');
        for(const r of [0n,nil,9223372036854775807n,e.object(11n,42n),e.create(token|256n,0n)])check(e.get(r)===nil && e.lastError()===0n,'invalid/exact token absent');
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        before:0
        first:true:1
        second:true:1
        absent:true
        """)
  }
}
