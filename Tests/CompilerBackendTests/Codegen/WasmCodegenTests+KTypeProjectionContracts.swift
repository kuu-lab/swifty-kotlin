import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func checkedKTypeProjectionConstructionValidatesNullablePairAndPreservesVariance() throws {
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName(
        "__kk_ktypeprojection_create_checked", argumentCount: 2))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName(
        "__kk_ktypeprojection_create_checked", argumentCount: 1))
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
      ("checked", "__kk_ktypeprojection_create_checked", 2, true),
      ("box", "kk_enum_box_ordinal", 3, false), ("type", "__kk_ktype_create", 3, false),
      ("isType", "kk_op_is", 2, false), ("message", "__kk_throwable_message", 1, false),
      ("error", "__kk_illegal_argument_exception_new_message", 1, false),
    ]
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
    for (i, text) in [
      "Star projection must have no type specified.",
      "The projection variance IN requires type to be specified.",
      "The projection variance OUT requires type to be specified.",
      "The projection variance INVARIANT requires type to be specified.", "IN", "OUT", "INVARIANT",
    ].enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(text))
      let v = arena.appendExpr(k)
      fixture.function(
        Int32(50 + i), "literal" + String(i), [],
        [.constValue(result: v, value: k), .returnValue(v)])
    }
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
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        const nil=-9223372036854775808n,kv=29493861653517863n;
        function id(s){let h=14695981039346656037n;for(const b of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(b))*1099511628211n);return h&((1n<<55n)-1n)||1n}
        const token=s=>BigInt.asIntN(64,(id(s)<<9n)|6n);
        const t=e.type(1n,0n,0n),tn=e.type(1n,0n,1n);
        const i=e.box(1n,e.literal4(),kv),o=e.box(2n,e.literal5(),kv),inv=e.box(0n,e.literal6(),kv);
        function read(h,off){return new DataView(e.memory.buffer).getBigInt64(Number(h)+off,true)}
        function good(p,type,v){return p>16n&&read(p,-16)===-9023n&&read(p,-8)===4n&&read(p,16)===type&&read(p,24)===v&&e.lastError()===0n}
        function check(v,t,w){return good(e.checked(v,t),t,w)}
        function string(h){const p=Number(read(h,0)),n=Number(read(h,16));return new TextDecoder().decode(new Uint8Array(e.memory.buffer,p,n))}
        function err(v,t){const p=e.checked(v,t),ex=e.lastError();if(p!==0n||ex===0n||e.isType(ex,token('kotlin.IllegalArgumentException'))!==1n)return 'NO ERROR';return string(e.message(ex))}
        console.log(String(check(inv,t,2n)));console.log(String(check(i,tn,0n)));console.log(String(check(o,t,1n)));
        const star=e.checked(nil,nil);console.log(String(good(star,0n,-1n)));console.log(String(star!==e.checked(nil,nil)));
        for(const [v,typ] of [[nil,t],[i,nil],[o,nil],[inv,nil]])console.log(err(v,typ));
        console.log(String(check(inv,t,2n)));
        console.log(String(good(e.checked(nil,0n),0n,-1n)));
        console.log(String(err(i,0n)===string(e.literal1())));
        console.log(String(check(0n,t,2n)&&check(1n,tn,0n)&&check(2n,t,1n)));
        console.log(String(check(123n,t,2n)));
        console.log(String(check(e.box(123n,e.literal6(),kv),t,2n)));
        console.log(String(check(inv,tn,2n)));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        true
        true
        true
        true
        true
        Star projection must have no type specified.
        The projection variance IN requires type to be specified.
        The projection variance OUT requires type to be specified.
        The projection variance INVARIANT requires type to be specified.
        true
        true
        true
        true
        true
        true
        true
        """)
  }
}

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

extension WasmCodegenTests {
  @Test func projectedVarianceUsesCanonicalEnumEntries() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var declarations: [KIRDeclID] = []
    func function(_ id: Int32, _ name: String, _ params: [KIRParameter], _ body: [KIRInstruction]) {
      declarations.append(
        arena.appendDecl(
          .function(
            makeFunction(symbol: SymbolID(rawValue: id), name: name, params: params, body: body))))
    }
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_get_variance", argumentCount: 1))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("__kk_ktypeprojection_get_variance", argumentCount: 2)
    )
    let wrappers: [(String, String, Int)] = [
      ("get", "__kk_ktypeprojection_get_variance", 1),
      ("projection", "__kk_ktypeprojection_create", 2),
      ("box", "kk_enum_box_ordinal", 3),
      ("record", "$__kk_wasm_token_record", 1),
      ("type", "__kk_ktype_create", 3),
    ]
    appendWasmRuntimeWrapperDeclarations(
      wrappers, arena: arena, type: type, interner: interner,
      declarations: &declarations, buildWrapper: makeFunction)
    for (i, name) in ["IN", "OUT", "INVARIANT", "different", "other"].enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(name))
      let v = arena.appendExpr(k)
      function(
        Int32(50 + i), "name" + String(i), [], [.constValue(result: v, value: k), .returnValue(v)])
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
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        const nil=-9223372036854775808n;
        const early=e.get(nil)===nil;
        function id(s){let h=14695981039346656037n;for(const b of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(b))*1099511628211n);return h&((1n<<55n)-1n)||1n}
        const kv=id('kotlin.reflect.KVariance'),sc=id('Sample'),oc=id('Other');
        const t=e.type(1n,0n,0n);
        const inv=e.get(e.projection(t,2n)), inV=e.get(e.projection(t,0n)), out=e.get(e.projection(t,1n));
        console.log(String(inv===e.box(0n,e.name2(),kv)));
        console.log(String(inV===e.box(1n,e.name0(),kv)));
        console.log(String(out===e.box(2n,e.name1(),kv)));
        console.log(String(e.get(e.projection(0n,-1n))===nil));
        const a=e.box(0n,e.name3(),sc),b=e.box(0n,e.name4(),sc),x=e.box(1n,e.name4(),sc),y=e.box(0n,e.name4(),oc);
        console.log(String(a===b));console.log(String(a!==x));console.log(String(a!==y));console.log(String(a===e.box(0n,e.name3(),sc)));
        const v=new DataView(e.memory.buffer);
        function read(h,o){return v.getBigInt64(Number(h)+o,true)}
        function check(h,ord,cls,name){if(h<16n)return false;let raw=read(h,24), bytes=Number(read(raw,0)),len=Number(read(raw,16));return read(h,-16)===-9018n&&read(h,-8)===5n&&read(h,16)===ord&&read(h,32)===cls&&new TextDecoder().decode(new Uint8Array(e.memory.buffer,bytes,len))===name}
        console.log(String(check(inv,0n,kv,'INVARIANT')));
        console.log(String(check(inV,1n,kv,'IN')));
        console.log(String(check(out,2n,kv,'OUT')));
        console.log(String(check(a,0n,sc,'different')));
        console.log(String(e.get(e.projection(t,123n))===inv));
        console.log(String(e.get(t)===nil&&e.get(nil)===nil&&e.get(0n)===nil&&early));
        console.log(String(e.box(nil,e.name0(),kv)===nil));
        const zero=e.box(5n,e.name3(),0n),neg=e.box(-4n,e.name4(),0n);
        console.log(String(zero===e.box(5n,e.name4(),0n)&&zero!==neg&&neg===e.box(-4n,e.name3(),0n)));
        const huge=e.box(4294967296n,e.name4(),sc);
        console.log(String(huge!==a&&huge===e.box(4294967296n,e.name3(),sc)));
        const rec=e.record(kv), payloadBefore=[24,32,40,48,56,64,80].map(o=>read(rec,o));
        const extra=e.box(20n,e.name3(),kv);
        console.log(String(rec===e.record(kv)&&extra===e.box(20n,e.name4(),kv)&&payloadBefore.every((x,i)=>x===read(rec,[24,32,40,48,56,64,80][i]))));
        const pairs=[];for(let c=1n;c<=32n;c++)for(let o=0n;o<16n;o++)pairs.push([c+500n,o,e.box(o,e.name3(),c+500n)]);
        console.log(String(pairs.every(([c,o,box])=>box===e.box(o,e.name4(),c))&&new Set(pairs.map(x=>x[2])).size===512&&e.get(e.projection(t,2n))===inv));
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        == Array(repeating: "true", count: 19).joined(separator: "\n"))
  }
}
