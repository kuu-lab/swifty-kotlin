import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kClassCompanionMetadataReturnsCanonicalTypedClass() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
    #expect(
      WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_companion_object", argumentCount: 1))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_companion_object", argumentCount: 2))
    for (i, name) in [
      "get", "create", "register", "nested", "badRegister", "object", "isType", "edge",
    ].enumerated() {
      let p = fixture.param(
        name == "register" || name == "nested"
          ? 3 : ["create", "badRegister", "isType", "edge"].contains(name) ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result: KIRExprID
      switch name {
      case "get": result = fixture.call("__kk_kclass_companion_object", a, &body)
      case "create": result = fixture.call("__kk_kclass_create", a, &body)
      case "register": result = fixture.call("__kk_kclass_register_companion", a, &body)
      case "nested": result = fixture.call("__kk_kclass_register_nested_class", a, &body)
      case "badRegister": result = fixture.call("__kk_kclass_register_companion", a, &body)
      case "object": result = fixture.call("kk_object_new", [fixture.int(11), a[0]], &body)
      case "edge": result = fixture.call("__kk_type_register_super", a, &body)
      default: result = fixture.call("kk_op_is", a, &body)
      }
      body.append(.returnValue(result))
      fixture.function(Int32(30 + i), name, p, body)
    }
    for (i, name) in ["Default.Companion", "Named.Custom", "Other"].enumerated() {
      let k = KIRExprKind.stringLiteral(interner.intern(name))
      let v = arena.appendExpr(k)
      fixture.function(
        Int32(50 + i), "name" + String(i), [], [.constValue(result: v, value: k), .returnValue(v)])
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
        const check=(ok,msg)=>{if(!ok)throw Error(msg)};
        const nil=-9223372036854775808n;
        const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
        const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n);
        const typeNames=['KClass','KClassifier','KAnnotatedElement','KDeclarationContainer'].map(s=>'kotlin.reflect.'+s);
        const types=typeNames.map(token);
        const d=token('Default'),n=token('Named'),x=token('NoCompanion'),dc=token('Default.Companion'),nc=token('Named.Custom'),oc=token('Other');
        const dn=e.name0(),nn=e.name1(),on=e.name2();
        const dclass=e.create(d,on),nclass=e.create(n,on),xclass=e.create(x,on);
        const expectedD=e.create(dc,dn),expectedN=e.create(nc,nn);
        e.register(d,dc,dn);e.register(n,nc,nn);e.nested(d,oc,on);
        const rows=[[dclass,expectedD],[nclass,expectedN],[xclass,nil]];
        let old=true;
        for(const [k,expected] of rows){
         const v=e.get(k);if(v!==0n)old=false;
         console.log([v===expected,v===expected,...types.map(t=>e.isType(v,t)===1n)].join(':'));
        }
        check(!old,"zero companion stub");
        check(e.get(dclass)===expectedD,'unrelated nested row');
        e.register(d,0n,on);e.badRegister(d,oc);check(e.get(dclass)===expectedD,'zero/incomplete ignored');
        e.register(d,oc,on);check(e.get(dclass)===e.create(oc,on),'last valid registration wins');
        const late=e.create(765n,on);check(e.get(late)===nil,'missing prior registration');
        e.register(765n,nc,nn);check(e.get(late)===expectedN,'late registration');
        for(const v of [0n,nil,9223372036854775807n,e.object(42n)])check(e.get(v)===nil,'invalid KClass');
        check(e.get(e.create(d|256n,on))===nil,'exact token incl nullable bit');
        check(e.isType(expectedD,token('kotlin.String'))===0n,'KClass not String');
        const src=hash('Custom'),dst=hash('Parent');e.edge(src,dst);
        check(e.isType(e.object(src),token('Parent'))===1n,'ordinary nominal graph preserved');
        check(e.isType(e.object(src),token('kotlin.reflect.KClass'))===0n,'ordinary object not KClass');
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        true:true:true:true:true:true
        true:true:true:true:true:true
        true:true:false:false:false:false
        """)
  }
}

extension WasmCodegenTests {
  @Test
  func kClassModifierFlagsReadLatestRegisteredMetadataWithoutStubs() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
    let names = [
      "data", "sealed", "value", "interface", "object", "enum", "abstract", "final", "open",
      "inner", "companion", "fun",
    ]
    for name in names {
      let callee = "__kk_kclass_is_" + name
      #expect(WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 1))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 0))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(callee, argumentCount: 2))
    }
    for (i, name) in names.enumerated() {
      let p = fixture.param(1)
      let arg = arena.appendExpr(.symbolRef(p[0].symbol))
      var body: [KIRInstruction] = [.constValue(result: arg, value: .symbolRef(p[0].symbol))]
      let res = fixture.call("__kk_kclass_is_" + name, [arg], &body)
      body.append(.returnValue(res))
      fixture.function(Int32(i + 1), "flag" + String(i), p, body)
    }
    for (i, name) in ["create", "register", "unrelated", "object"].enumerated() {
      let p = fixture.param(name == "register" ? 2 : 1)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let str = KIRExprKind.stringLiteral(interner.intern("Probe"))
      let lit = arena.appendExpr(str)
      body.append(.constValue(result: lit, value: str))
      let result: KIRExprID
      switch name {
      case "create": result = fixture.call("__kk_kclass_create", [a[0], lit], &body)
      case "register":
        result = fixture.call(
          "__kk_kclass_register_metadata", [a[0], lit, lit, fixture.int(0), a[1], fixture.int(0), fixture.int(0), fixture.int(0)],
          &body)
      case "unrelated": result = fixture.call("__kk_kclass_register_object", [a[0], fixture.int(0)], &body)
      default: result = fixture.call("kk_object_new", [fixture.int(3), a[0]], &body)
      }
      body.append(.returnValue(result))
      fixture.function(Int32(30 + i), name, p, body)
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
        const check=(ok,msg)=>{if(!ok)throw Error(msg)};
        const row=(k)=>Array.from({length:12},(_,i)=>String(e['flag'+i](k))).join('');
        const cases=[['Plain',256],['Open',512],['Abstract',128],['Sealed',2],['Data',257],['Value',260],['Face',136],['Obj',272],['En',288],['Inner',1280],['Companion',2320],['FunFace',4232]];
        let old=true;
        for (let i=0;i<cases.length;i++){
         const [name,flags]=cases[i],token=(BigInt(i+100)<<9n)|6n,k=e.create(token);
         e.register(token,BigInt(flags));e.unrelated(token);
         const observed=row(k);if(observed!=='000000000000')old=false;
         console.log(name+':'+observed);
         check(e.create(token)===k,'cached KClass identity');
        }
        check(!old,"all zero flag stubs");
        let token=8888n,k=e.create(token);
        check(row(k)==='000000000000','unknown flags');
        e.register(token,4096n);check(row(k)==='000000000001','late registration');
        e.register(token,256n);check(row(k)==='000000010000','latest metadata');
        e.unrelated(token);check(row(k)==='000000010000','ignore unrelated record');
        const bits=[0,1,2,3,4,5,7,8,9,10,11,12];
        for(let n=0;n<15;n++){e.register(token,1n<<BigInt(n));const expected=bits.map(x=>x===n?'1':'0').join('');check(row(k)===expected,'exact flag bit '+n)}
        const nullable=e.create(token|256n);check(row(nullable)==='000000000000','exact distinct token');
        for(const bad of [0n,-9223372036854775808n,9223372036854775807n,e.object(42n)])check(row(bad)==='000000000000','non-KClass flags');
        """)
    let output = try #require(run)
    #expect(output.status == 0, Comment(rawValue: output.stderr))
    let expected = """
      Plain:000000010000
      Open:000000001000
      Abstract:000000100000
      Sealed:010000000000
      Data:100000010000
      Value:001000010000
      Face:000100100000
      Obj:000010010000
      En:000001010000
      Inner:000000010100
      Companion:000010010010
      FunFace:000100100001

      """
    #expect(output.stdout == expected)
  }
}

extension WasmCodegenTests {
  @Test func kClassObjectInstanceCallsRegisteredInitializerAndPropagatesThrowable() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let lastError = SymbolID(rawValue: 80)
    let calls = SymbolID(rawValue: 81)
    let initialized = SymbolID(rawValue: 82)
    let failure = SymbolID(rawValue: 83)
    let declarations = [lastError, calls, initialized, failure].map {
      arena.appendDecl(.global(KIRGlobal(symbol: $0, type: type)))
    }
    var fixture = WasmRuntimeKIRFixture(
      arena: arena, type: type, interner: interner,
      initialDeclarations: declarations, buildWrapper: makeFunction)
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_object_instance", argumentCount: 1))
    #expect(
      !WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_object_instance", argumentCount: 2))
    let wrappers: [(String, String, Int, Bool)] = [
      ("get", "__kk_kclass_object_instance", 1, true), ("create", "__kk_kclass_create", 2, false),
      ("register", "__kk_kclass_register_object", 3, false),
      ("badRegister", "__kk_kclass_register_object", 2, false),
      ("nested", "__kk_kclass_register_nested_class", 3, false),
      ("object", "kk_object_new", 2, false),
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
    for (i, symbol) in [lastError, calls, initialized, failure].enumerated() {
      let v = arena.appendExpr(.unit)
      fixture.function(
        Int32(30 + i), ["lastError", "calls", "initialized", "failure"][i], [],
        [.loadGlobal(result: v, symbol: symbol), .returnValue(v)])
    }
    let prev = arena.appendExpr(.unit)
    let flag = arena.appendExpr(.unit)
    var success: [KIRInstruction] = [.loadGlobal(result: prev, symbol: calls)]
    let next = fixture.call("kk_op_add", [prev, fixture.int(1)], &success)
    success.append(.storeGlobal(value: next, symbol: calls))
    success.append(.loadGlobal(result: flag, symbol: initialized))
    success.append(.jumpIfEqual(lhs: flag, rhs: fixture.int(1), target: 9))
    success.append(.storeGlobal(value: fixture.int(1), symbol: initialized))
    success.append(.label(9))
    success.append(.returnUnit)
    fixture.function(90, "ensureInit", [], success)
    let saved = arena.appendExpr(.unit)
    fixture.function(
      91, "failedInit", [], [.loadGlobal(result: saved, symbol: failure), .rethrow(value: saved)])
    for (i, name) in ["successSlot", "failureSlot"].enumerated() {
      let v = arena.appendExpr(.unit)
      fixture.function(
        Int32(92 + i), name, [],
        [
          .constValue(result: v, value: .symbolRef(SymbolID(rawValue: Int32(90 + i)))),
          .returnValue(v),
        ])
    }
    var setup: [KIRInstruction] = []
    let lit = KIRExprKind.stringLiteral(interner.intern("initializer failed"))
    let msg = arena.appendExpr(lit)
    setup.append(.constValue(result: msg, value: lit))
    let err = fixture.call("__kk_illegal_state_exception_new_message", [msg], &setup)
    setup.append(.storeGlobal(value: err, symbol: failure))
    setup.append(.returnValue(err))
    fixture.function(94, "setup", [], setup)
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
        const check=(ok,msg)=>{if(!ok)throw Error(msg)};
        const nil=-9223372036854775808n;
        const token=100n*512n+6n,other=101n*512n+6n,fail=102n*512n+6n;
        const k=e.create(token,0n),missing=e.create(other,0n),f=e.create(fail,0n);
        const obj=e.object(2n,700n),otherObj=e.object(2n,701n);
        const success=e.successSlot(),failure=e.failureSlot();check(success!==0n&&failure!==0n,'real table refs');
        e.register(token,obj,success);e.nested(token,other,0n);e.badRegister(token,otherObj);
        console.log('before:'+e.initialized());
        const first=e.get(k);console.log('first:'+(first===obj)+':'+e.initialized());
        const second=e.get(k);console.log('second:'+(second===first)+':'+e.initialized());
        console.log('absent:'+(e.get(missing)===nil));
        check(first!==0n,"zero objectInstance stub");
        check(e.calls()===2n&&e.lastError()===0n,'ensure-init called for each query, no throw, initializer idempotent');
        const err=e.setup();e.register(fail,otherObj,failure);
        check(e.get(f)===nil && e.lastError()===err,'exact thrown identity');
        check(e.get(k)===obj && e.lastError()===0n,'success recovers exception channel');
        e.register(token,otherObj,0n);const c=e.calls();check(e.get(k)===otherObj && e.calls()===c && e.lastError()===0n,'latest registration/no init');
        for(const r of [0n,nil,9223372036854775807n,e.object(11n,42n),e.create(token|256n,0n)])check(e.get(r)===nil && e.lastError()===0n,'invalid/exact token absent');
        """)
    let result = try #require(run)
    #expect(result.status == 0, Comment(rawValue: result.stderr))
    #expect(
      result.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        before:0
        first:true:1
        second:true:1
        absent:true
        """)
  }
}
