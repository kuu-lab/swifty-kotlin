import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func reflectedProjectionTypePreservesExactKTypeAndStarNull() throws {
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
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_get_type", argumentCount: 1))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_get_type", argumentCount: 2))
    let wrappers: [(String, String, Int)] = [
      ("get", "__kk_ktypeprojection_get_type", 1),
      ("projection", "__kk_ktypeprojection_create", 2),
      ("type", "__kk_ktype_create", 3),
      ("object", "kk_object_new", 2),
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
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        const nil=-9223372036854775808n;
        const early=e.get(nil)===nil;
        const s=e.type(1n,0n,0n), sn=e.type(1n,0n,1n), i=e.type(2n,0n,0n);
        console.log(String(e.get(e.projection(s,2n))===s));
        console.log(String(e.get(e.projection(sn,0n))===sn));
        console.log(String(e.get(e.projection(i,1n))===i));
        console.log(String(e.get(e.projection(0n,-1n))===nil));
        console.log(String(e.get(e.projection(s,2n))!==e.get(e.projection(i,2n))));
        console.log(String(early));
        console.log(String(e.get(e.projection(s,-1n))===nil));
        console.log(String(e.get(e.projection(0n,2n))===nil));
        console.log(String(e.get(e.projection(nil,2n))===nil));
        console.log(String(e.get(s)===nil));
        console.log(String(e.get(0n)===nil));
        console.log(String(e.get(nil)===nil));
        console.log(String(e.get(9223372036854775807n)===nil));
        const p=e.projection(s,2n);
        console.log(String(e.get(p+1n)===nil));
        console.log(String(e.get(p)===s&&e.get(p)===s));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 15).joined(separator: "\n"))
  }
}
