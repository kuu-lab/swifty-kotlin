import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func starProjectionFactorySharesCanonicalTypedHandle() throws {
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
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_star", argumentCount: 0))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_star", argumentCount: 1))
    let wrappers: [(String, String, Int)] = [
      ("star", "__kk_ktypeprojection_star", 0),
      ("projection", "__kk_ktypeprojection_create", 2),
      ("type", "__kk_ktype_create", 3),
    ]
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
        const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e=(await WebAssembly.instantiate(mod,{})).exports;
        const star=e.star();
        console.log(String(star===e.star()));
        console.log(String(star===e.projection(0n,-1n)));
        console.log(String(star===e.projection(0n,-1n)));
        console.log(String(star===e.projection(0n,-1n)));
        const t=e.type(5n,0n,0n),p=e.projection(t,2n);
        console.log(String(star!==p));
        console.log(String(star!==0n));
        console.log(String(star===e.projection(t,-1n)));
        const v=new DataView(e.memory.buffer);
        console.log(String(star>16n&&v.getBigInt64(Number(star)-16,true)===-9023n&&v.getBigInt64(Number(star)-8,true)===4n));
        console.log(String(star>16n&&v.getBigInt64(Number(star)+16,true)===0n&&v.getBigInt64(Number(star)+24,true)===-1n));
        console.log(String(v.getBigInt64(Number(p)+16,true)===t&&v.getBigInt64(Number(p)+24,true)===2n));
        console.log(String(p!==e.projection(t,2n)));
        const f=(await WebAssembly.instantiate(mod,{})).exports;
        const first=f.projection(0n,-1n);console.log(String(first!==0n&&first===f.star()&&first===f.projection(0n,-1n)));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 12).joined(separator: "\n"))
  }
}
