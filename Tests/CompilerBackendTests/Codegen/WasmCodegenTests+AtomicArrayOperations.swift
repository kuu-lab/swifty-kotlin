import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func atomicIntArrayKeepsIndependentCellsAndWraps() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    let wrappers: [(String, String, Int)] = [
      ("newArray", "kk_atomic_int_array_create", 1),
      ("size", "kk_atomic_int_array_size", 1),
      ("load", "__kk_atomic_int_array_load", 2),
      ("store", "__kk_atomic_int_array_store", 3),
      ("exchange", "__kk_atomic_int_array_exchange", 3),
      ("cas", "__kk_atomic_int_array_compareAndExchange", 4),
      ("fa", "__kk_atomic_int_array_fetchAndAdd", 3),
      ("af", "__kk_atomic_int_array_addAndFetch", 3),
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
        e.store(a,0n,2147483647n); console.log(String(e.load(a,0n)===2147483647n));
        console.log(String(e.fa(a,0n,1n)===2147483647n&&e.load(a,0n)===-2147483648n));
        console.log(String(e.af(a,0n,-1n)===2147483647n));
        console.log(String(e.exchange(a,0n,-7n)===2147483647n&&e.load(a,0n)===-7n));
        console.log(String(e.cas(a,0n,0n,99n)===-7n&&e.load(a,0n)===-7n));
        console.log(String(e.cas(a,0n,-7n,42n)===-7n&&e.load(a,0n)===42n));
        e.store(a,1n,-9n);console.log(String(e.load(a,0n)===42n&&e.load(a,1n)===-9n&&e.load(b,1n)===0n));
        console.log(String(a!==b&&a!==z&&b!==z));
        const big=e.newArray(150000n);
        console.log(String(e.size(big)===150000n&&e.load(big,149999n)===0n&&e.load(a,0n)===42n));
        e.store(big,149999n,123n);console.log(String(e.load(big,149999n)===123n&&e.load(big,0n)===0n));
        console.log(String(e.size(e.newArray(-1n))===0n));
        console.log(String(e.store(a,0n,4294967295n)===0n&&e.load(a,0n)===-1n&&e.fa(a,0n,4294967298n)===-1n&&e.load(a,0n)===1n));
        console.log(String(e.load(a,-1n)===0n&&e.load(a,2n)===0n&&e.store(a,2n,123n)===0n&&e.exchange(a,-1n,123n)===0n&&e.cas(a,2n,0n,2n)===0n&&e.fa(a,2n,1n)===0n&&e.af(a,2n,1n)===0n&&e.load(a,0n)===1n));
        const obj=e.object(3n,7777n);console.log(String(e.size(obj)===0n&&e.load(obj,0n)===0n&&e.store(obj,0n,1n)===0n&&e.size(0n)===0n&&e.load(0n,0n)===0n));
        let trapped=false;try { e.newArray(9223372036854775807n) }catch(x){trapped=x instanceof WebAssembly.RuntimeError}console.log(String(trapped&&e.load(a,0n)===1n));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 17).joined(separator: "\n"))
  }
}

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

extension WasmCodegenTests {
  @Test func atomicReferenceArrayInitializesNullAndRetainsIdentity() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    let declarations = [lastError].map {
      arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type)))
    }
    var fixture = WasmRuntimeKIRFixture(
      arena: arena, type: type, interner: interner,
      initialDeclarations: declarations, buildWrapper: makeFunction)
    let wrappers: [(String, String, Int, Bool)] = [
      ("newArray", "kk_atomic_ref_array_new", 1, true),
      ("size", "kk_atomic_ref_array_size", 1, true),
      ("load", "kk_atomic_ref_array_loadAt", 2, true),
      ("store", "kk_atomic_ref_array_storeAt", 3, true),
      ("exchange", "kk_atomic_ref_array_exchangeAt", 3, false),
      ("object", "kk_object_new", 2, false),
      ("newInt", "kk_atomic_int_array_create", 1, false),
      ("intLoad", "__kk_atomic_int_array_load", 2, false),
      ("newLong", "kk_atomic_long_array_create", 1, false),
      ("longLoad", "__kk_atomic_long_array_load", 2, false),
    ]
    for (_, name, arity, _) in wrappers.prefix(5) {
      #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: arity + 1))
    }
    for (i, w) in wrappers.enumerated() {
      let p = fixture.param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var b: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let thrown = w.3 ? arena.appendExpr(.unit) : nil
      let result = fixture.call(w.1, a, &b, thrown: thrown)
      if let thrown { b.append(.storeGlobal(value: thrown, symbol: lastError)) }
      b.append(.returnValue(result))
      fixture.function(Int32(i + 1), w.0, p, b)
    }
    let v = arena.appendExpr(.unit)
    fixture.function(40, "lastError", [], [.loadGlobal(result: v, symbol: lastError), .returnValue(v)])
    let module = KIRModule(
      files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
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
        const a=e.newArray(2n),b=e.newArray(2n),z=e.newArray(0n);
        console.log(String(e.size(a)===2n&&e.size(z)===0n&&e.lastError()===0n));
        console.log(String(e.load(a,0n)===nil&&e.load(a,1n)===nil&&e.lastError()===0n));
        e.store(a,0n,x);console.log(String(e.load(a,0n)===x&&e.lastError()===0n));
        console.log(String(e.exchange(a,0n,y)===x&&e.load(a,0n)===y));
        console.log(String(e.exchange(a,0n,nil)===y&&e.load(a,0n)===nil));
        e.store(a,1n,x);console.log(String(e.load(a,1n)===x&&e.load(b,1n)===nil));
        console.log(String(a!==b&&a!==z&&b!==z&&x!==y));
        const big=e.newArray(150000n);console.log(String(e.size(big)===150000n&&e.load(big,149999n)===nil&&e.load(a,1n)===x));
        e.store(big,149999n,y);console.log(String(e.load(big,149999n)===y&&e.load(big,0n)===nil));
        console.log(String(e.size(e.newArray(-1n))===0n&&e.lastError()===0n));
        console.log(String(e.store(a,0n,0n)===0n&&e.load(a,0n)===0n&&e.exchange(a,0n,9223372036854775807n)===0n&&e.load(a,0n)===9223372036854775807n));
        console.log(String(e.exchange(a,0n,nil)===9223372036854775807n&&e.load(a,0n)===nil));
        console.log(String(e.load(a,-1n)===0n&&e.load(a,2n)===0n&&e.store(a,2n,x)===0n&&e.exchange(a,2n,y)===0n&&e.lastError()===0n&&e.load(a,1n)===x));
        console.log(String(e.size(x)===0n&&e.load(x,0n)===0n&&e.store(x,0n,y)===0n&&e.exchange(x,0n,y)===0n&&e.load(0n,0n)===0n));
        const ia=e.newInt(2n),la=e.newLong(2n);
        console.log(String(e.size(ia)===0n&&e.size(la)===0n&&e.store(ia,0n,x)===0n&&e.store(la,0n,y)===0n&&e.intLoad(ia,0n)===0n&&e.longLoad(la,0n)===0n&&e.intLoad(a,1n)===0n&&e.longLoad(a,1n)===0n));
        let trap=false;try{e.newArray(9223372036854775807n)}catch(x){trap=x instanceof WebAssembly.RuntimeError}
        console.log(String(trap&&e.load(a,1n)===x));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 16).joined(separator: "\n"))
  }
}

extension WasmCodegenTests {
  @Test func atomicReferenceArrayOfCopiesGenericStorage() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    let declarations = [lastError].map {
      arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type)))
    }
    var fixture = WasmRuntimeKIRFixture(
      arena: arena, type: type, interner: interner,
      initialDeclarations: declarations, buildWrapper: makeFunction)
    let wrappers: [(String, String, Int, Bool)] = [
      ("copy", "kk_atomic_ref_array_of", 1, false),
      ("newArray", "kk_array_new", 1, false),
      ("tag", "kk_array_tag_type", 2, false),
      ("setArray", "kk_array_set", 3, true),
      ("getArray", "kk_array_get_inbounds", 2, false),
      ("size", "kk_atomic_ref_array_size", 1, true),
      ("load", "kk_atomic_ref_array_loadAt", 2, true),
      ("store", "kk_atomic_ref_array_storeAt", 3, true),
      ("object", "kk_object_new", 2, false),
    ]
    #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_atomic_ref_array_of", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_atomic_ref_array_of", argumentCount: 2))
    for (i, w) in wrappers.enumerated() {
      let p = fixture.param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var b: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let thrown = w.3 ? arena.appendExpr(.unit) : nil
      let result = fixture.call(w.1, a, &b, thrown: thrown)
      if let thrown { b.append(.storeGlobal(value: thrown, symbol: lastError)) }
      b.append(.returnValue(result))
      fixture.function(Int32(i + 1), w.0, p, b)
    }
    let v = arena.appendExpr(.unit)
    fixture.function(40, "lastError", [], [.loadGlobal(result: v, symbol: lastError), .returnValue(v)])
    let module = KIRModule(
      files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    guard nodePath() != nil else { return }
    let run = try runUnderNode(
      emission.bytes,
      script: """
        import fs from 'node:fs';
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports,nil=-9223372036854775808n;
        const x=e.object(3n,7777n),y=e.object(3n,7777n);
        const a=e.tag(e.newArray(3n),15971088300238287n);
        e.setArray(a,0n,x);e.setArray(a,1n,nil);e.setArray(a,2n,y);
        const b=e.copy(a);
        console.log(String(e.size(b)===3n&&e.lastError()===0n));
        console.log(String(e.load(b,0n)===x&&e.load(b,1n)===nil&&e.load(b,2n)===y));
        e.setArray(a,0n,y);console.log(String(e.load(b,0n)===x&&e.getArray(a,0n)===y));
        e.store(b,2n,x);console.log(String(e.getArray(a,2n)===y&&e.load(b,2n)===x));
        const c=e.copy(a);console.log(String(b!==c&&e.load(c,0n)===y&&e.load(b,0n)===x));
        const z=e.copy(e.newArray(0n));console.log(String(e.size(z)===0n&&e.size(e.copy(e.newArray(0n)))===0n));
        console.log(String(e.size(e.copy(x))===0n&&e.size(e.copy(0n))===0n&&e.size(e.copy(nil))===0n));
        const raw=e.newArray(4n);
        e.setArray(raw,0n,0n);e.setArray(raw,1n,9223372036854775807n);e.setArray(raw,2n,-7n);e.setArray(raw,3n,nil);
        const r=e.copy(raw);console.log(String(e.size(r)===4n&&e.load(r,0n)===0n&&e.load(r,1n)===9223372036854775807n&&e.load(r,2n)===-7n&&e.load(r,3n)===nil));
        const large=e.tag(e.newArray(150000n),15971088300238287n);
        e.setArray(large,0n,0n);e.setArray(large,149999n,x);const l=e.copy(large);
        console.log(String(e.size(l)===150000n&&e.load(l,149999n)===x&&e.load(l,0n)===0n));
        e.setArray(large,149999n,y);console.log(String(e.load(l,149999n)===x&&e.getArray(large,149999n)===y));
        console.log(String(e.size(e.copy(b))===0n&&e.load(b,0n)===x));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 11).joined(separator: "\n"))
  }
}
