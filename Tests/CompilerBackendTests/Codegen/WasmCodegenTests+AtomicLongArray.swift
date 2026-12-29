import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func atomicLongArrayPreservesFullWidthCellsAndWraps() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    let wrappers: [(String, String, Int)] = [
      ("newArray", "kk_atomic_long_array_create", 1),
      ("size", "kk_atomic_long_array_size", 1),
      ("load", "__kk_atomic_long_array_load", 2),
      ("store", "__kk_atomic_long_array_store", 3),
      ("exchange", "__kk_atomic_long_array_exchange", 3),
      ("cas", "__kk_atomic_long_array_compareAndExchange", 4),
      ("fa", "__kk_atomic_long_array_fetchAndAdd", 3),
      ("af", "__kk_atomic_long_array_addAndFetch", 3),
      ("newIntArray", "kk_atomic_int_array_create", 1),
      ("intLoad", "__kk_atomic_int_array_load", 2),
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
        const a=e.newArray(2n), b=e.newArray(2n),z=e.newArray(0n);
        console.log(String(e.size(a)===2n&&e.size(z)===0n));
        console.log(String(e.load(a,0n)===0n&&e.load(a,1n)===0n));
        e.store(a,0n,9223372036854775807n); console.log(String(e.load(a,0n)===9223372036854775807n));
        console.log(String(e.fa(a,0n,1n)===9223372036854775807n&&e.load(a,0n)===-9223372036854775808n));
        console.log(String(e.af(a,0n,-1n)===9223372036854775807n));
        console.log(String(e.exchange(a,0n,-7n)===9223372036854775807n&&e.load(a,0n)===-7n));
        console.log(String(e.cas(a,0n,0n,99n)===-7n&&e.load(a,0n)===-7n));
        console.log(String(e.cas(a,0n,-7n,42n)===-7n&&e.load(a,0n)===42n));
        e.store(a,1n,-9n);console.log(String(e.load(a,0n)===42n&&e.load(a,1n)===-9n&&e.load(b,1n)===0n));
        console.log(String(a!==b&&a!==z&&b!==z));
        const big=e.newArray(150000n);
        console.log(String(e.size(big)===150000n&&e.load(big,149999n)===0n&&e.load(a,0n)===42n));
        e.store(big,149999n,123n);console.log(String(e.load(big,149999n)===123n&&e.load(big,0n)===0n));
        console.log(String(e.size(e.newArray(-1n))===0n));
        console.log(String(e.store(a,0n,4294967295n)===0n&&e.load(a,0n)===4294967295n&&e.fa(a,0n,4294967298n)===4294967295n&&e.load(a,0n)===8589934593n));
        console.log(String(e.load(a,-1n)===0n&&e.load(a,2n)===0n&&e.store(a,2n,123n)===0n&&e.exchange(a,-1n,123n)===0n&&e.cas(a,2n,0n,2n)===0n&&e.fa(a,2n,1n)===0n&&e.af(a,2n,1n)===0n&&e.load(a,0n)===8589934593n));
        const obj=e.object(3n,7777n);console.log(String(e.size(obj)===0n&&e.load(obj,0n)===0n&&e.store(obj,0n,1n)===0n&&e.size(0n)===0n&&e.load(0n,0n)===0n));
        let trapped=false;try { e.newArray(9223372036854775807n) }catch(x){trapped=x instanceof WebAssembly.RuntimeError}console.log(String(trapped&&e.load(a,0n)===8589934593n));
        const intArray=e.newIntArray(2n);console.log(String(e.size(intArray)===0n&&e.store(intArray,0n,123n)===0n&&e.intLoad(intArray,0n)===0n&&e.intLoad(a,0n)===0n));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 18).joined(separator: "\n"))
  }
}
