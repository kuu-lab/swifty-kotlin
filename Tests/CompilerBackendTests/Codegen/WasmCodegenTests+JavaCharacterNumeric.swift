import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func javaCharacterNumericValueMatchesPinnedAllCodepoints() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    let wrappers: [(String, String, Int)] = [("numeric", "__kk_char_numeric_value", 1)]
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_char_numeric_value", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_char_numeric_value", argumentCount: 2))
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
        let h=14695981039346656037n;
        for(let point=0;point<=0x10ffff;point++){
         const bits=BigInt.asUintN(32,e.numeric(BigInt(point)));
         for(let shift=0n;shift<32n;shift+=8n)h=BigInt.asUintN(64,(h^((bits>>shift)&255n))*1099511628211n);
        }
        console.log(h.toString(16));
        console.log(String(e.numeric(-1n)===-1n&&e.numeric(0x110000n)===-1n&&e.numeric(9223372036854775807n)===-1n));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "5dfaa772fac66c59\ntrue")
  }
}
