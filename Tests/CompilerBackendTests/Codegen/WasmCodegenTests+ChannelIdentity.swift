import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func channelIdentityBridgePreservesCompleteCarrierAndHandleIdentity() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_identity", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_identity", argumentCount: 2))
    let wrappers: [(String, String, Int)] = [
      ("identity", "__kk_identity", 1),
      ("primitive", "kk_primitive_identity", 1),
      ("array", "kk_array_new", 1),
    ]
    appendWasmRuntimeWrapperDeclarations(
      wrappers, arena: arena, type: type, interner: interner,
      declarations: &declarations, buildWrapper: makeFunction)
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
        const a=e.array(2n),b=e.array(2n);
        console.log(String(e.identity(a)===a));
        console.log(String(e.identity(a)!==b));
        const values=[0n,1n,-1n,-9223372036854775808n,9223372036854775807n,0x3ff0000000000000n,0x7ff8000000000000n,a,b,4294967296n,2147483648n,-2147483649n];
        for(const v of values) {
         const i=e.identity(v);
         if(i!==e.primitive(v))throw Error('primitive difference');
         console.log(String(i===v));
        }
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 14).joined(separator: "\n"))
  }
}
