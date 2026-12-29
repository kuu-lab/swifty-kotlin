import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func reflectedProjectionTypePreservesExactKTypeAndStarNull() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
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
