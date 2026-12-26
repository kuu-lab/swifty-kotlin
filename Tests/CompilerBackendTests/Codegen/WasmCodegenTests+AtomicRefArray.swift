import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func atomicReferenceArrayInitializesNullAndRetainsIdentity() throws {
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
      ("newArray", "kk_atomic_ref_array_new", 1, true),
      ("size", "kk_atomic_ref_array_size", 1, true),
      ("load", "kk_atomic_ref_array_loadAt", 2, true),
      ("store", "kk_atomic_ref_array_storeAt", 3, true),
      ("exchange", "kk_atomic_ref_array_exchangeAt", 3, false),
      ("object", "kk_object_new", 2, false),
      ("newInt", "kk_atomic_int_array_create", 1, false),
      ("intLoad", "__kk_atomic_int_array_load", 2, false),
      ("newLong", "kk_atomic_long_array_create", 1, false),
      ("longLoad", "__kk_atomic_long_array_load", 2, false),
    ]
    for (_, name, arity, _) in wrappers.prefix(5) {
      #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity + 1))
    }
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
        const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e=(await WebAssembly.instantiate(mod,{})).exports,nil=-9223372036854775808n;
        const x=e.object(3n,7777n),y=e.object(3n,7777n);
        const a=e.newArray(2n),b=e.newArray(2n),z=e.newArray(0n);
        console.log(String(e.size(a)===2n&&e.size(z)===0n&&e.lastError()===0n));
        console.log(String(e.load(a,0n)===nil&&e.load(a,1n)===nil&&e.lastError()===0n));
        e.store(a,0n,x);console.log(String(e.load(a,0n)===x&&e.lastError()===0n));
        console.log(String(e.exchange(a,0n,y)===x&&e.load(a,0n)===y));
        console.log(String(e.exchange(a,0n,nil)===y&&e.load(a,0n)===nil));
        e.store(a,1n,x);console.log(String(e.load(a,1n)===x&&e.load(b,1n)===nil));
        console.log(String(a!==b&&a!==z&&b!==z&&x!==y));
        const big=e.newArray(150000n);console.log(String(e.size(big)===150000n&&e.load(big,149999n)===nil&&e.load(a,1n)===x));
        e.store(big,149999n,y);console.log(String(e.load(big,149999n)===y&&e.load(big,0n)===nil));
        console.log(String(e.size(e.newArray(-1n))===0n&&e.lastError()===0n));
        console.log(String(e.store(a,0n,0n)===0n&&e.load(a,0n)===0n&&e.exchange(a,0n,9223372036854775807n)===0n&&e.load(a,0n)===9223372036854775807n));
        console.log(String(e.exchange(a,0n,nil)===9223372036854775807n&&e.load(a,0n)===nil));
        console.log(String(e.load(a,-1n)===0n&&e.load(a,2n)===0n&&e.store(a,2n,x)===0n&&e.exchange(a,2n,y)===0n&&e.lastError()===0n&&e.load(a,1n)===x));
        console.log(String(e.size(x)===0n&&e.load(x,0n)===0n&&e.store(x,0n,y)===0n&&e.exchange(x,0n,y)===0n&&e.load(0n,0n)===0n));
        const ia=e.newInt(2n),la=e.newLong(2n);
        console.log(String(e.size(ia)===0n&&e.size(la)===0n&&e.store(ia,0n,x)===0n&&e.store(la,0n,y)===0n&&e.intLoad(ia,0n)===0n&&e.longLoad(la,0n)===0n&&e.intLoad(a,1n)===0n&&e.longLoad(a,1n)===0n));
        let trap=false;try{e.newArray(9223372036854775807n)}catch(x){trap=x instanceof WebAssembly.RuntimeError}
        console.log(String(trap&&e.load(a,1n)===x));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 16).joined(separator: "\n"))
  }
}
