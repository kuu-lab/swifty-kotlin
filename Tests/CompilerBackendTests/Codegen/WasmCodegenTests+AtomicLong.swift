import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func atomicLongOperationsPreserveFullWidthAndWrap() throws {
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
      ("newLong", "kk_atomic_long_create", 1),
      ("load", "__kk_atomic_long_load", 1),
      ("store", "__kk_atomic_long_store", 2),
      ("exchange", "__kk_atomic_long_exchange", 2),
      ("set", "kk_atomic_long_compareAndSet", 3),
      ("cas", "__kk_atomic_long_compareAndExchange", 3),
      ("fa", "__kk_atomic_long_fetchAndAdd", 2),
      ("af", "__kk_atomic_long_addAndFetch", 2),
      ("fi", "__kk_atomic_long_fetchAndIncrement", 1),
      ("fd", "__kk_atomic_long_fetchAndDecrement", 1),
      ("inc", "__kk_atomic_long_incrementAndFetch", 1),
      ("dec", "__kk_atomic_long_decrementAndFetch", 1),
      ("object", "kk_object_new", 2),
    ]
    for (_, name, arity) in wrappers.dropLast() {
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
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    guard nodePath() != nil else { return }
    let run = try runUnderNode(
      emission.bytes,
      script: """
        import fs from 'node:fs';
        const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
        const e=(await WebAssembly.instantiate(mod,{})).exports;
        const a=e.newLong(9223372036854775807n), b=e.newLong(-7n);
        console.log(String(e.load(a)===9223372036854775807n));
        console.log(String(e.fi(a)===9223372036854775807n&&e.load(a)===-9223372036854775808n));
        console.log(String(e.fd(a)===-9223372036854775808n&&e.load(a)===9223372036854775807n));
        console.log(String(e.inc(a)===-9223372036854775808n));
        console.log(String(e.dec(a)===9223372036854775807n));
        console.log(String(e.fa(a,2n)===9223372036854775807n&&e.load(a)===-9223372036854775807n));
        console.log(String(e.af(a,-2n)===9223372036854775807n));
        console.log(String(e.exchange(a,-9n)===9223372036854775807n&&e.load(a)===-9n));
        console.log(String(e.set(a,0n,10n)===0n&&e.load(a)===-9n));
        console.log(String(e.set(a,-9n,10n)===1n&&e.load(a)===10n));
        console.log(String(e.cas(a,-9n,3n)===10n&&e.load(a)===10n));
        console.log(String(e.cas(a,10n,3n)===10n&&e.load(a)===3n));
        e.store(a,-1n);console.log(String(e.load(a)===-1n));
        console.log(String(e.load(b)===-7n&&a!==b));
        const c=e.newLong(-9223372036854775808n);
        console.log(String(e.load(c)===-9223372036854775808n&&e.store(c,4294967298n)===0n&&e.load(c)===4294967298n));
        console.log(String(e.set(c,4294967298n,4294967295n)===1n&&e.load(c)===4294967295n));
        console.log(String(e.fa(c,4294967298n)===4294967295n&&e.load(c)===8589934593n));
        const obj=e.object(3n,7777n);console.log(String(e.load(obj)===0n&&e.store(obj,1n)===0n&&e.exchange(obj,1n)===0n&&e.set(obj,0n,1n)===0n&&e.cas(obj,0n,1n)===0n&&e.fa(obj,1n)===0n&&e.af(obj,1n)===0n&&e.inc(obj)===0n&&e.dec(obj)===0n&&e.fi(obj)===0n&&e.fd(obj)===0n));
        console.log(String(e.load(0n)===0n&&e.store(0n,1n)===0n&&e.set(0n,0n,1n)===0n));
        const f=(await WebAssembly.instantiate(mod,{})).exports;
        console.log(String(f.load(f.newLong(42n))===42n&&e.load(c)===8589934593n));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 20).joined(separator: "\n"))
  }
}
