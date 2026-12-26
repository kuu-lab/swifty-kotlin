import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func threadLocalHandleCachesNullAndIsolatesIndependentValues() throws {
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
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_thread_local_new", argumentCount: 0))
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_thread_local_store", argumentCount: 2))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_thread_local_store", argumentCount: 1))
    let wrappers: [(String, String, Int)] = [
      ("newLocal", "__kk_thread_local_new", 0),
      ("has", "__kk_thread_local_has_value", 1),
      ("value", "__kk_thread_local_value", 1),
      ("store", "__kk_thread_local_store", 2),
      ("remove", "__kk_thread_local_remove", 1),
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
        const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e=(await WebAssembly.instantiate(mod,{})).exports,nil=-9223372036854775808n;
        const early=e.has(0n)===0n&&e.value(0n)===nil;
        const a=e.newLocal(),b=e.newLocal();
        let calls=0;
        function get(h,init){if(e.has(h)===0n)e.store(h,init());return e.value(h)}
        const initial=()=>{calls++;return nil};
        console.log(String(get(a,initial)===nil&&calls===1));
        console.log(String(get(a,initial)===nil&&calls===1));
        e.store(a,123n);console.log(String(get(a,initial)===123n&&calls===1));
        console.log(String(get(b,()=>555n)===555n));
        e.store(a,nil);console.log(String(get(a,initial)===nil&&calls===1));
        e.remove(a);console.log(String(get(a,initial)===nil&&calls===2));
        console.log(String(get(b,()=>555n)===555n));
        e.remove(b);console.log(String(get(b,()=>555n)===555n));
        console.log(String(early));
        console.log(String(a!==0n&&b!==0n&&a!==b));
        console.log(String(e.has(a)===1n&&e.value(a)===nil));
        e.remove(a);console.log(String(e.has(a)===0n&&e.value(a)===nil));
        e.store(a,0n);console.log(String(e.has(a)===1n&&e.value(a)===0n));
        const obj=e.object(4n,7777n);
        console.log(String(e.store(obj,99n)===0n&&e.has(obj)===0n&&e.value(obj)===nil&&e.remove(obj)===0n));
        e.store(a,9223372036854775807n);console.log(String(e.has(a)===1n&&e.value(a)===9223372036854775807n));
        console.log(String(e.store(0n,1n)===0n&&e.has(nil)===0n&&e.value(nil)===nil&&e.remove(0n)===0n));
        const f=(await WebAssembly.instantiate(mod,{})).exports,fa=f.newLocal();
        console.log(String(f.has(fa)===0n&&f.value(fa)===nil&&e.value(a)===9223372036854775807n));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 17).joined(separator: "\n"))
  }
}
