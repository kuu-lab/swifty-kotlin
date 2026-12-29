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
    let wrappers: [(String, String, Int)] = [
      ("enabled", "__kk_assertions_enabled", 0),
      ("set", "kk_assertions_set_enabled", 1)
    ]
    for (_, name, arity) in wrappers {
      #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity + 1))
    }
    appendWasmRuntimeWrapperDeclarations(
      wrappers, arena: arena, type: type, interner: interner,
      declarations: &declarations, buildWrapper: makeFunction)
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
