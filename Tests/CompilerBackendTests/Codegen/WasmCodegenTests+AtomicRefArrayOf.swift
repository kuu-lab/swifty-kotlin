import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func atomicReferenceArrayOfCopiesGenericStorage() throws {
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
      ("copy", "kk_atomic_ref_array_of", 1, false),
      ("newArray", "kk_array_new", 1, false),
      ("tag", "kk_array_tag_type", 2, false),
      ("setArray", "kk_array_set", 3, true),
      ("getArray", "kk_array_get_inbounds", 2, false),
      ("size", "kk_atomic_ref_array_size", 1, true),
      ("load", "kk_atomic_ref_array_loadAt", 2, true),
      ("store", "kk_atomic_ref_array_storeAt", 3, true),
      ("object", "kk_object_new", 2, false),
    ]
    #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_atomic_ref_array_of", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_atomic_ref_array_of", argumentCount: 2))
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
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports,nil=-9223372036854775808n;
        const x=e.object(3n,7777n),y=e.object(3n,7777n);
        const a=e.tag(e.newArray(3n),15971088300238287n);
        e.setArray(a,0n,x);e.setArray(a,1n,nil);e.setArray(a,2n,y);
        const b=e.copy(a);
        console.log(String(e.size(b)===3n&&e.lastError()===0n));
        console.log(String(e.load(b,0n)===x&&e.load(b,1n)===nil&&e.load(b,2n)===y));
        e.setArray(a,0n,y);console.log(String(e.load(b,0n)===x&&e.getArray(a,0n)===y));
        e.store(b,2n,x);console.log(String(e.getArray(a,2n)===y&&e.load(b,2n)===x));
        const c=e.copy(a);console.log(String(b!==c&&e.load(c,0n)===y&&e.load(b,0n)===x));
        const z=e.copy(e.newArray(0n));console.log(String(e.size(z)===0n&&e.size(e.copy(e.newArray(0n)))===0n));
        console.log(String(e.size(e.copy(x))===0n&&e.size(e.copy(0n))===0n&&e.size(e.copy(nil))===0n));
        const raw=e.newArray(4n);
        e.setArray(raw,0n,0n);e.setArray(raw,1n,9223372036854775807n);e.setArray(raw,2n,-7n);e.setArray(raw,3n,nil);
        const r=e.copy(raw);console.log(String(e.size(r)===4n&&e.load(r,0n)===0n&&e.load(r,1n)===9223372036854775807n&&e.load(r,2n)===-7n&&e.load(r,3n)===nil));
        const large=e.tag(e.newArray(150000n),15971088300238287n);
        e.setArray(large,0n,0n);e.setArray(large,149999n,x);const l=e.copy(large);
        console.log(String(e.size(l)===150000n&&e.load(l,149999n)===x&&e.load(l,0n)===0n));
        e.setArray(large,149999n,y);console.log(String(e.load(l,149999n)===x&&e.getArray(large,149999n)===y));
        console.log(String(e.size(e.copy(b))===0n&&e.load(b,0n)===x));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 11).joined(separator: "\n"))
  }
}
