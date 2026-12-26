import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func nullableDoubleCharConversionBoxesDecimalDigitsAndPreservesNull() throws {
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
    #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_char_toDoubleOrNull", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_char_toDoubleOrNull", argumentCount: 2))
    let wrappers: [(String, String, Int)] = [
      ("double", "kk_char_toDoubleOrNull", 1),
      ("int", "kk_char_toIntOrNull", 1),
      ("unbox", "__kk_wasm_unbox_double", 1),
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
        const check=(ok,msg)=>{if(!ok)throw Error(msg)};
        const view=new DataView(new ArrayBuffer(8));
        let count=0,hash=14695981039346656037n;
        for(let i=0;i<=65535;i++){
          const raw=e.double(BigInt(i)), digit=e.int(BigInt(i));
          check((raw===nil)===(digit===nil),'null mismatch '+i);
          if(raw===nil)continue;
          const bits=e.unbox(raw);
          view.setBigInt64(0,bits,true);
          check(raw!==bits && view.getFloat64(0,true)===Number(digit),'incorrect boxed value '+i);
          count++;
          hash=BigInt.asUintN(64,(hash ^ BigInt(i))*1099511628211n);
          hash=BigInt.asUintN(64,(hash ^ bits)*1099511628211n);
        }
        console.log(count+':'+hash);
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "370:7118218642434017948")
  }
}
