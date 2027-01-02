import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func kClassArrayIdentityUsesCanonicalComponentWithoutReplacingErasedClass() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
    let wrappers: [(String, String, Int)] = [
      ("create", "__kk_kclass_create", 2),
      ("createArray", "__kk_kclass_create_array", 3),
      ("component", "__kk_array_component_type", 2),
      ("object", "kk_object_new", 2),
      ("isOpen", "__kk_kclass_is_open", 1),
      ("isFinal", "__kk_kclass_is_final", 1),
      ("register", "__kk_kclass_register_metadata", 8),
    ]
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_create_array", argumentCount: 3))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_create_array", argumentCount: 2))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_create_array", argumentCount: 4))
    for (i, w) in wrappers.enumerated() {
      let p = fixture.param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result = fixture.call(w.1, a, &body)
      body.append(.returnValue(result))
      fixture.function(Int32(i + 1), w.0, p, body)
    }
    let lit = KIRExprKind.stringLiteral(interner.intern("kotlin.Array"))
    let name = arena.appendExpr(lit)
    fixture.function(30, "name", [], [.constValue(result: name, value: lit), .returnValue(name)])
    let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    let result = try runUnderNode(emission.bytes, script: """
      import fs from 'node:fs';
      const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
      const e=(await WebAssembly.instantiate(mod,{})).exports;
      const check=(ok,msg)=>{if(!ok)throw Error(msg)};
      const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
      const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n);
      const arr=token('kotlin.Array'),name=e.name(),nil=-9223372036854775808n;
      const i=e.component(3n,0n),s=e.component(2n,0n),a=e.component(1n,0n),n=e.component(arr,i);
      const n2=e.component(arr,s);
      check(i!==s&&i!==a&&n!==n2&&i!==0n,'distinct component descriptors');
      const ki=e.createArray(arr,name,i),ks=e.createArray(arr,name,s),ka=e.createArray(arr,name,a),kn=e.createArray(arr,name,n);
      console.log([ki===e.createArray(arr,name,i),ki===ks,ki===ka,kn===ki].join(':'));
      check(kn!==e.createArray(arr,name,n2)&&kn===e.createArray(arr,name,e.component(arr,i)),'canonical nested component');
      const plain=e.create(arr,name);
      check([ki,ks,ka,kn].every(x=>x!==plain)&&e.create(arr,name)===plain,'specialized-first keeps erased cache');
      for(const bad of [0n,nil,9223372036854775807n,e.object(3n,42n),i+1n]){
        check(e.createArray(arr,name,bad)===plain,'invalid descriptor degrades to erased class');
      }
      const nullable=e.createArray(arr|256n,name,i);
      check(nullable!==ki&&nullable===e.createArray(arr|256n,name,i),'exact owner token incl nullable bit');
      const secondToken=token('Other');
      const other=e.createArray(secondToken,name,i);
      check(other!==ki&&other===e.createArray(secondToken,name,i),'exact token keyed cache');
      // Reuse the existing token metadata list. Specialized cache rows must
      // not shadow either earlier or later real metadata registrations.
      e.register(arr,name,name,0n,512n,0n,0n,0n);
      for(const k of [plain,ki,ks,ka,kn])check(e.isOpen(k)===1n&&e.isFinal(k)===0n,'late metadata shared');
      const extra=e.createArray(arr,name,e.component(4n,0n));
      check(e.isOpen(extra)===1n&&e.isOpen(ki)===1n,'cache row cannot shadow metadata');
      e.register(arr,name,name,0n,256n,0n,0n,0n);
      for(const k of [plain,ki,ks,ka,kn,extra])check(e.isOpen(k)===0n&&e.isFinal(k)===1n,'latest metadata wins');
      check(e.createArray(arr,name,i)===ki&&e.create(arr,name)===plain,'metadata does not alter identity');
      """)
    let run = try #require(result)
    #expect(run.status == 0, Comment(rawValue: run.stderr))
    #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == "true:false:false:false")
  }
}

extension WasmCodegenTests {
  @Test func kClassIsInstanceUsesStoredTokenAndCanonicalArrayComponent() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    var fixture = WasmRuntimeKIRFixture(arena: arena, type: type, interner: interner, buildWrapper: makeFunction)
    let wrappers: [(String, String, Int)] = [
      ("create", "__kk_kclass_create", 2),
      ("createArray", "__kk_kclass_create_array", 3),
      ("component", "__kk_array_component_type", 2),
      ("object", "kk_object_new", 2),
      ("array", "kk_array_new", 1),
      ("tag", "kk_array_tag_type", 2),
      ("tagComponent", "__kk_array_tag_component", 2),
      ("isInstance", "__kk_kclass_isInstance", 2),
      ("isType", "kk_op_is", 2),
      ("edge", "__kk_type_register_super", 2),
      ("enumBox", "kk_enum_box_ordinal", 3),
    ]
    #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_isInstance", argumentCount: 2))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_isInstance", argumentCount: 1))
    #expect(!WasmRuntimeHelpers.isEmittedHelperName("__kk_kclass_isInstance", argumentCount: 3))
    for (i, w) in wrappers.enumerated() {
      let p = fixture.param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let result = fixture.call(w.1, a, &body)
      body.append(.returnValue(result))
      fixture.function(Int32(i + 1), w.0, p, body)
    }
    for (i, text) in ["wrong-name", "hi", "RED"].enumerated() {
      let lit = KIRExprKind.stringLiteral(interner.intern(text))
      let v = arena.appendExpr(lit)
      fixture.function(Int32(30 + i), "literal" + String(i), [], [.constValue(result: v, value: lit), .returnValue(v)])
    }
    let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: nil, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    let result = try runUnderNode(emission.bytes, script: """
      import fs from 'node:fs';
      const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
      const e=(await WebAssembly.instantiate(mod,{})).exports,nil=-9223372036854775808n;
      const check=(ok,msg)=>{if(!ok)throw Error(msg)};
      const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
      const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n),arr=token('kotlin.Array'),name=e.literal0();
      const descriptor=(t,element=0n)=>e.component(t,element);
      const i=descriptor(3n),s=descriptor(2n),a=descriptor(1n),n=descriptor(arr,i);
      const ki=e.createArray(arr,name,i),ks=e.createArray(arr,name,s),ka=e.createArray(arr,name,a),kn=e.createArray(arr,name,n);
      const plain=e.create(arr,name),ref=(c,count=1n)=>e.tagComponent(e.tag(e.array(count),hash('kotlin.Array')),c);
      const ints=ref(i),strs=ref(s),any=ref(a),nested=ref(n),primitive=e.tag(e.array(1n),hash('kotlin.IntArray'));
      const is=(k,v)=>e.isInstance(k,v)===1n;
      console.log([is(ki,ints),is(ki,strs),is(ki,any),is(ks,strs),is(ka,ints),is(ka,strs),is(ka,any)].join(':'));
      console.log([is(kn,nested),is(kn,ints),is(ki,nested),is(ka,nested),is(ki,primitive),is(ki,nil)].join(':'));
      const parent=hash('Parent'),child=hash('Child'),other=hash('Other');
      e.edge(child,parent);
      const pp=e.object(3n,parent),cc=e.object(3n,child),oo=e.object(3n,other);
      const kp=e.create(token('Parent'),name),kc=e.create(token('Child'),name),kany=e.create(1n,name);
      console.log([is(kp,pp),is(kp,cc),is(kc,pp),is(kp,oo),is(kany,oo),is(kany,nil)].join(':'));
      const str=e.literal1(),kstr=e.create(2n,name),kseq=e.create(token('kotlin.CharSequence'),name);
      const color=token('Color'),kcolor=e.create(color,name),red=e.enumBox(0n,e.literal2(),hash('Color'));
      console.log([is(kstr,str),is(kstr,oo),is(kseq,str),is(kcolor,red),is(kcolor,oo),is(kcolor,nil)].join(':'));
      // Unknown element type follows Native's erased-Any fallback; empty
      // tagged arrays preserve the allocation's component, not its elements.
      const untyped=e.tag(e.array(0n),hash('kotlin.Array'));
      check(is(plain,ints)&&is(plain,strs)&&is(plain,nested)&&!is(plain,primitive),'erased nominal Array');
      check(is(ka,untyped)&&!is(ki,untyped)&&is(ki,ref(i,0n))&&!is(ks,ref(i,0n)),'unknown and empty components');
      const nestedAny=e.createArray(arr,name,descriptor(arr,a));
      check(is(nestedAny,nested)&&!is(nestedAny,ints),'nested covariance');
      const fake=e.object(11n,hash('kotlin.Array'));
      check(!is(ki,fake)&&!is(ka,fake),'nominal object is not backing reference array');
      for(const bad of [0n,nil,9223372036854775807n,oo,ki+1n,e.object(2n,-9021n)]){
        check(!is(bad,ints)&&!is(bad,nil),'invalid KClass returns false');
      }
      // Non-component tokens delegate to the single existing type check.
      // This does not assert broader primitive boxing correctness: that is
      // covered by the independent primitive identity changes.
      for(const t of [1n,2n,3n,4n,7n,8n,11n,14n,token('Parent'),token('Color'),token('Parent')|256n]){
        const k=e.create(t,name);
        for(const v of [0n,nil,1n,2n,pp,cc,oo,str,red,ints])check(e.isInstance(k,v)===e.isType(v,t),'exact stored token');
      }
      """)
    let run = try #require(result)
    #expect(run.status == 0, Comment(rawValue: run.stderr))
    // Pinned Kotlin 2.4.20 JVM reflection/carrier matrix.
    #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
      true:false:false:true:true:true:true
      true:false:false:true:false:false
      true:true:false:false:true:false
      true:false:true:true:false:false
      """)
  }
}
