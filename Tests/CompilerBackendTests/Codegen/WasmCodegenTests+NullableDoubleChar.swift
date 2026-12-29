import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func nullableDoubleCharConversionBoxesDecimalDigitsAndPreservesNull() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_char_toDoubleOrNull", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_char_toDoubleOrNull", argumentCount: 2))
    let wrappers: [(String, String, Int)] = [
      ("double", "kk_char_toDoubleOrNull", 1),
      ("int", "kk_char_toIntOrNull", 1),
      ("unbox", "__kk_wasm_unbox_double", 1),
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
