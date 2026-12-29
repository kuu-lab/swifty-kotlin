import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func atomicBooleanOperationsReturnOldValuesAndIsolateHandles() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    let wrappers: [(String, String, Int)] = [
      ("newBool", "kk_atomic_bool_create", 1),
      ("load", "__kk_atomic_bool_load", 1),
      ("store", "__kk_atomic_bool_store", 2),
      ("exchange", "__kk_atomic_bool_exchange", 2),
      ("cas", "__kk_atomic_bool_compareAndExchange", 3),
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
        const e=(await WebAssembly.instantiate(mod,{})).exports;
        const a=e.newBool(0n),b=e.newBool(1n);
        console.log(String(e.load(a)===0n));
        console.log(String(e.load(b)===1n));
        e.store(a,1n); console.log(String(e.load(a)===1n));
        console.log(String(e.exchange(a,0n)===1n&&e.load(a)===0n));
        console.log(String(e.cas(a,1n,0n)===0n&&e.load(a)===0n));
        console.log(String(e.cas(a,0n,1n)===0n&&e.load(a)===1n));
        console.log(String(e.cas(a,1n,0n)===1n&&e.load(a)===0n));
        console.log(String(e.load(b)===1n));
        console.log(String(a!==0n&&b!==0n&&a!==b));
        const c=e.newBool(-99n);
        console.log(String(e.load(c)===1n&&e.exchange(c,0n)===1n&&e.load(c)===0n));
        console.log(String(e.cas(c,0n,-100n)===0n&&e.load(c)===1n));
        console.log(String(e.cas(c,-8n,0n)===1n&&e.load(c)===0n));
        console.log(String(e.store(c,123n)===0n&&e.load(c)===1n));
        const obj=e.object(3n,7777n);
        console.log(String(e.store(obj,1n)===0n&&e.load(obj)===0n&&e.exchange(obj,1n)===0n&&e.cas(obj,0n,1n)===0n));
        console.log(String(e.store(0n,1n)===0n&&e.load(0n)===0n&&e.exchange(0n,1n)===0n&&e.cas(0n,0n,1n)===0n));
        const f=(await WebAssembly.instantiate(mod,{})).exports;
        console.log(String(f.load(f.newBool(0n))===0n&&e.load(c)===1n));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 16).joined(separator: "\n"))
  }
}
