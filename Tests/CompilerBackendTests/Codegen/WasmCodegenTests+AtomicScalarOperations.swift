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

extension WasmCodegenTests {
  @Test func atomicIntOperationsWrapAndReturnCorrectValues() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    let wrappers: [(String, String, Int)] = [
      ("newInt", "kk_atomic_int_create", 1),
      ("load", "__kk_atomic_int_load", 1),
      ("store", "__kk_atomic_int_store", 2),
      ("exchange", "__kk_atomic_int_exchange", 2),
      ("set", "kk_atomic_int_compareAndSet", 3),
      ("cas", "__kk_atomic_int_compareAndExchange", 3),
      ("fa", "__kk_atomic_int_fetchAndAdd", 2),
      ("af", "__kk_atomic_int_addAndFetch", 2),
      ("fi", "__kk_atomic_int_fetchAndIncrement", 1),
      ("fd", "__kk_atomic_int_fetchAndDecrement", 1),
      ("inc", "__kk_atomic_int_incrementAndFetch", 1),
      ("dec", "__kk_atomic_int_decrementAndFetch", 1),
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
        const a=e.newInt(2147483647n), b=e.newInt(-7n);
        console.log(String(e.load(a)===2147483647n));
        console.log(String(e.fi(a)===2147483647n&&e.load(a)===-2147483648n));
        console.log(String(e.fd(a)===-2147483648n&&e.load(a)===2147483647n));
        console.log(String(e.inc(a)===-2147483648n));
        console.log(String(e.dec(a)===2147483647n));
        console.log(String(e.fa(a,2n)===2147483647n&&e.load(a)===-2147483647n));
        console.log(String(e.af(a,-2n)===2147483647n));
        console.log(String(e.exchange(a,-9n)===2147483647n&&e.load(a)===-9n));
        console.log(String(e.set(a,0n,10n)===0n&&e.load(a)===-9n));
        console.log(String(e.set(a,-9n,10n)===1n&&e.load(a)===10n));
        console.log(String(e.cas(a,-9n,3n)===10n&&e.load(a)===10n));
        console.log(String(e.cas(a,10n,3n)===10n&&e.load(a)===3n));
        e.store(a,-1n);console.log(String(e.load(a)===-1n));
        console.log(String(e.load(b)===-7n&&a!==b));
        const c=e.newInt(4294967295n);
        console.log(String(e.load(c)===-1n&&e.store(c,4294967298n)===0n&&e.load(c)===2n));
        console.log(String(e.set(c,4294967298n,4294967295n)===1n&&e.load(c)===-1n));
        console.log(String(e.fa(c,4294967298n)===-1n&&e.load(c)===1n));
        const obj=e.object(3n,7777n);console.log(String(e.load(obj)===0n&&e.store(obj,1n)===0n&&e.exchange(obj,1n)===0n&&e.set(obj,0n,1n)===0n&&e.cas(obj,0n,1n)===0n&&e.fa(obj,1n)===0n&&e.af(obj,1n)===0n&&e.inc(obj)===0n&&e.dec(obj)===0n&&e.fi(obj)===0n&&e.fd(obj)===0n));
        console.log(String(e.load(0n)===0n&&e.store(0n,1n)===0n&&e.set(0n,0n,1n)===0n));
        const f=(await WebAssembly.instantiate(mod,{})).exports;
        console.log(String(f.load(f.newInt(42n))===42n&&e.load(c)===1n));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 20).joined(separator: "\n"))
  }
}

extension WasmCodegenTests {
  @Test func atomicLongOperationsPreserveFullWidthAndWrap() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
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
