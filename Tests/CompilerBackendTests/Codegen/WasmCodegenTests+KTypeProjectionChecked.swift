import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func checkedKTypeProjectionConstructionValidatesNullablePairAndPreservesVariance() throws {
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName(
        "__kk_ktypeprojection_create_checked", argumentCount: 2))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName(
        "__kk_ktypeprojection_create_checked", argumentCount: 1))
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    var declarations = [lastError].map {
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
    let wrappers: [(String, String, Int, Bool)] = [
      ("checked", "__kk_ktypeprojection_create_checked", 2, true),
      ("box", "kk_enum_box_ordinal", 3, false), ("type", "__kk_ktype_create", 3, false),
      ("isType", "kk_op_is", 2, false), ("message", "__kk_throwable_message", 1, false),
      ("error", "__kk_illegal_argument_exception_new_message", 1, false),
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
    let v = arena.appendExpr(.unit)
    function(40, "lastError", [], [.loadGlobal(result: v, symbol: lastError), .returnValue(v)])
    for (i, text) in [
      "Star projection must have no type specified.",
      "The projection variance IN requires type to be specified.",
      "The projection variance OUT requires type to be specified.",
      "The projection variance INVARIANT requires type to be specified.", "IN", "OUT", "INVARIANT",
    ].enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(text))
      let v = arena.appendExpr(k)
      function(
        Int32(50 + i), "literal" + String(i), [],
        [.constValue(result: v, value: k), .returnValue(v)])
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
        const nil=-9223372036854775808n,kv=29493861653517863n;
        function id(s){let h=14695981039346656037n;for(const b of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(b))*1099511628211n);return h&((1n<<55n)-1n)||1n}
        const token=s=>BigInt.asIntN(64,(id(s)<<9n)|6n);
        const t=e.type(1n,0n,0n),tn=e.type(1n,0n,1n);
        const i=e.box(1n,e.literal4(),kv),o=e.box(2n,e.literal5(),kv),inv=e.box(0n,e.literal6(),kv);
        function read(h,off){return new DataView(e.memory.buffer).getBigInt64(Number(h)+off,true)}
        function good(p,type,v){return p>16n&&read(p,-16)===-9023n&&read(p,-8)===4n&&read(p,16)===type&&read(p,24)===v&&e.lastError()===0n}
        function check(v,t,w){return good(e.checked(v,t),t,w)}
        function string(h){const p=Number(read(h,0)),n=Number(read(h,16));return new TextDecoder().decode(new Uint8Array(e.memory.buffer,p,n))}
        function err(v,t){const p=e.checked(v,t),ex=e.lastError();if(p!==0n||ex===0n||e.isType(ex,token('kotlin.IllegalArgumentException'))!==1n)return 'NO ERROR';return string(e.message(ex))}
        console.log(String(check(inv,t,2n)));console.log(String(check(i,tn,0n)));console.log(String(check(o,t,1n)));
        const star=e.checked(nil,nil);console.log(String(good(star,0n,-1n)));console.log(String(star!==e.checked(nil,nil)));
        for(const [v,typ] of [[nil,t],[i,nil],[o,nil],[inv,nil]])console.log(err(v,typ));
        console.log(String(check(inv,t,2n)));
        console.log(String(good(e.checked(nil,0n),0n,-1n)));
        console.log(String(err(i,0n)===string(e.literal1())));
        console.log(String(check(0n,t,2n)&&check(1n,tn,0n)&&check(2n,t,1n)));
        console.log(String(check(123n,t,2n)));
        console.log(String(check(e.box(123n,e.literal6(),kv),t,2n)));
        console.log(String(check(inv,tn,2n)));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        true
        true
        true
        true
        true
        Star projection must have no type specified.
        The projection variance IN requires type to be specified.
        The projection variance OUT requires type to be specified.
        The projection variance INVARIANT requires type to be specified.
        true
        true
        true
        true
        true
        true
        true
        """)
  }
}
