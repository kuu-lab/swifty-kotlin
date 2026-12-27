import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func nativeIdentityHashUsesStableIdentityAndNullZero() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    func call(_ name: String, _ args: [KIRExprID], _ body: inout [KIRInstruction]) -> KIRExprID {
      let result = arena.appendExpr(.unit)
      body.append(
        .call(callee: interner.intern(name), arguments: args, result: result, canThrow: false))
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
    let wrappers: [(String, String, Int)] = [
      ("hash", "kk_native_identityHashCode", 1),
      ("identity", "__kk_wasm_identity_hash", 1),
      ("object", "kk_object_new", 2),
      ("result", "kk_runtime_result_success", 1),
      ("resultEq", "kk_runtime_result_equals", 2),
    ]
    for (_, name, arity) in wrappers.prefix(1) {
      #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity + 1))
    }
    for (i, w) in wrappers.enumerated() {
      let p = param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var b: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result = call(w.1, a, &b)
      b.append(.returnValue(result))
      function(Int32(i + 1), w.0, p, b)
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
        import assert from 'node:assert/strict';
        const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e=(await WebAssembly.instantiate(mod,{})).exports;
        const a=e.object(3n,7777n),b=e.object(3n,7777n);
        const r=e.result(42n),same=e.result(42n),different=e.result(43n);
        for (const scalar of [2147483647n,872415232n,-2147483648n,0n,-9223372036854775808n,
                              (1n<<32n)+same]) {
          assert.equal(e.resultEq(r,scalar),0n);
        }
        assert.equal(e.resultEq(r,r),1n);
        assert.equal(e.resultEq(r,same),1n);
        assert.equal(e.resultEq(r,different),0n);
        assert.equal(e.resultEq(r,a),0n);
        console.log(String(e.hash(0n)===0n&&e.hash(-9223372036854775808n)===0n));
        const h=e.hash(a),g=e.hash(b);
        console.log(String(e.hash(a)===h));
        console.log(String(e.hash(b)===g));
        const alias=a;console.log(String(e.hash(alias)===h));
        for(let i=0;i<100000;i++)e.object(3n,7777n);
        console.log(String(e.hash(a)===h&&e.hash(b)===g));
        console.log(String(a!==b&&h===e.identity(a)&&g===e.identity(b)));
        console.log(String(e.hash(17n)===17n));
        console.log(String(e.hash(-29n)===-29n));
        console.log(String(e.hash(4294967297n)===4294967297n));
        console.log(String(e.hash(9223372036854775807n)===9223372036854775807n));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 10).joined(separator: "\n"))
  }
}
