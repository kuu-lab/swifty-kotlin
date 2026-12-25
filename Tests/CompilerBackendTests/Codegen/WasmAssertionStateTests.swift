import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test(arguments: ["jvm", "legacy", "always-enable", "always-disable"])
  func assertionStateHonorsForcedModeAndInstanceIsolation(mode: String) throws {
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
      ("enabled", "__kk_assertions_enabled", 0),
      ("set", "kk_assertions_set_enabled", 1)
    ]
    for (_, name, arity) in wrappers {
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
      target: .wasmJS, diagnostics: nil, assertionsMode: try #require(AssertionsMode(rawValue: mode)))
    #expect(emission.stubbedCallees.isEmpty)
    guard nodePath() != nil else { return }
    let run = try runUnderNode(
      emission.bytes,
      script: """
        import fs from 'node:fs';
        const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e=(await WebAssembly.instantiate(mod,{})).exports;
        const f=(await WebAssembly.instantiate(mod,{})).exports;
        console.log(`initial:${e.enabled()}:${f.enabled()}`);
        for(const v of [1n,0n,-1n,2n,-9223372036854775808n,0n]) {
         console.log(`${v}:${e.set(v)}:${e.enabled()}:${f.enabled()}`);
        }
        console.log(`fresh:${(await WebAssembly.instantiate(mod,{})).exports.enabled()}`);
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    let initial = mode == "always-enable" ? 1 : 0
    let expected = """
        initial:\(initial):\(initial)
        1:0:1:\(initial)
        0:0:0:\(initial)
        -1:0:1:\(initial)
        2:0:1:\(initial)
        -9223372036854775808:0:1:\(initial)
        0:0:0:\(initial)
        fresh:\(initial)
        """ + "\n"
    #expect(result.stdout == expected)
  }
}
