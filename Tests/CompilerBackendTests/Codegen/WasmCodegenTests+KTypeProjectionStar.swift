import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func starProjectionFactorySharesCanonicalTypedHandle() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_star", argumentCount: 0))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_star", argumentCount: 1))
    let wrappers: [(String, String, Int)] = [
      ("star", "__kk_ktypeprojection_star", 0),
      ("projection", "__kk_ktypeprojection_create", 2),
      ("type", "__kk_ktype_create", 3),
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
