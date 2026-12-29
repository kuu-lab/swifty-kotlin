import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func atomicReferenceRawPayloadAndIdentityRoundTrip() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    let wrappers: [(String, String, Int)] = [
      ("newRef", "kk_atomic_ref_create", 1),
      ("load", "__kk_atomic_ref_load", 1),
      ("store", "__kk_atomic_ref_store", 2),
      ("exchange", "__kk_atomic_ref_exchange", 2),
      ("object", "kk_object_new", 2),
    ]
    for (_, name, arity) in wrappers.dropLast() {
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
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    guard nodePath() != nil else { return }
    let run = try runUnderNode(
      emission.bytes,
      script: """
        import fs from 'node:fs';
        const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e=(await WebAssembly.instantiate(mod,{})).exports,nil=-9223372036854775808n;
        const x=e.object(3n,7777n),y=e.object(3n,7777n);
        const a=e.newRef(nil),b=e.newRef(x);
        console.log(String(e.load(a)===nil));
        console.log(String(e.load(b)===x));
        e.store(a,x);console.log(String(e.load(a)===x));
        console.log(String(e.exchange(a,y)===x&&e.load(a)===y));
        console.log(String(e.exchange(a,nil)===y&&e.load(a)===nil));
        console.log(String(e.load(b)===x));
        console.log(String(x!==y&&a!==b&&a!==0n&&b!==0n));
        const c=e.newRef(0n);
        console.log(String(e.load(c)===0n&&e.store(c,9223372036854775807n)===0n&&e.load(c)===9223372036854775807n));
        console.log(String(e.exchange(c,-1n)===9223372036854775807n&&e.load(c)===-1n));
        console.log(String(e.exchange(c,0n)===-1n&&e.load(c)===0n));
        console.log(String(e.exchange(c,nil)===0n&&e.load(c)===nil));
        console.log(String(e.load(x)===0n&&e.store(x,1n)===0n&&e.exchange(x,y)===0n));
        console.log(String(e.load(0n)===0n&&e.store(0n,1n)===0n&&e.exchange(0n,y)===0n));
        const f=(await WebAssembly.instantiate(mod,{})).exports;
        console.log(String(f.load(f.newRef(42n))===42n&&e.load(c)===nil));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 14).joined(separator: "\n"))
  }
}
