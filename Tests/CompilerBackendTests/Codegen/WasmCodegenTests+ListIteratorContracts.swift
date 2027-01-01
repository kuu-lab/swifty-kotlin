import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
  @Test func readOnlyListIteratorUsesBidirectionalCursorAndOrdinarySourceDispatch() throws {
    let arena = KIRArena()
    let type = TypeSystem().anyType
    let errorSymbol = SymbolID(rawValue: 900)
    let chosenSymbol = SymbolID(rawValue: 901)
    let symbols = SymbolTable()
    let overrideName = "sourceListIterator"
    let overrideSymbol = symbols.define(
      kind: .function, name: interner.intern(overrideName), fqName: [interner.intern(overrideName)],
      declSite: nil, visibility: .public, flags: [])
    symbols.setExternalLinkName("linked.listIterator", for: overrideSymbol)
    let chosen = arena.appendExpr(.unit)
    let override = makeFunction(
      symbol: overrideSymbol, name: overrideName,
      params: [KIRParameter(symbol: SymbolID(rawValue: 902), type: type)],
      body: [.loadGlobal(result: chosen, symbol: chosenSymbol), .returnValue(chosen)])
    var fixture = WasmRuntimeKIRFixture(
      arena: arena, type: type, interner: interner,
      initialDeclarations: [
        arena.appendDecl(.global(KIRGlobal(symbol: errorSymbol, type: type))),
        arena.appendDecl(.global(KIRGlobal(symbol: chosenSymbol, type: type))),
        arena.appendDecl(.function(override)),
      ], buildWrapper: makeFunction)
    let methods: [(String, String, Bool)] = [
      ("next", "kk_list_iterator_next", true),
      ("hasNext", "kk_list_iterator_hasNext", false),
      ("hasPrevious", "kk_list_iterator_hasPrevious", false),
      ("previous", "kk_list_iterator_previous", true),
      ("nextIndex", "kk_list_iterator_nextIndex", false),
      ("previousIndex", "kk_list_iterator_previousIndex", false),
    ]
    for name in ["__kk_list_listIterator"] + methods.dropFirst(2).map({ $0.1 }) {
      #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 1))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 0))
      #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 2))
    }
    let wrappers: [(String, String, Int, Bool)] = [
      ("array", "kk_array_new", 1, false), ("arraySet", "kk_array_set", 3, false),
      ("list", "__kk_array_list_of", 2, false), ("empty", "__kk_emptyList", 0, false),
      ("direct", "__kk_list_listIterator", 1, false),
      ("checked", "__kk_list_listIterator_checked", 1, true),
      ("forward", "kk_list_iterator", 1, false),
      ("add", "__kk_wasm_mutable_list_add_storage", 2, true),
      ("subList", "kk_list_subList", 3, true),
      ("object", "kk_object_new", 2, false), ("isType", "kk_op_is", 2, false),
    ] + methods.map { ("raw" + $0.0, $0.1, 1, $0.2) }
    for (i, w) in wrappers.enumerated() {
      let p = fixture.param(w.2)
      let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
      var body: [KIRInstruction] = zip(a, p).map {
        .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
      }
      let thrown = w.3 ? arena.appendExpr(.unit) : nil
      let result = fixture.call(w.1, a, &body, thrown: thrown)
      if let thrown { body.append(.storeGlobal(value: thrown, symbol: errorSymbol)) }
      body.append(.returnValue(result))
      fixture.function(Int32(10 + i), w.0, p, body)
    }
    let listIteratorID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.collections.ListIterator")
    for (slot, method) in methods.enumerated() {
      let p = fixture.param(1)
      let receiver = arena.appendExpr(.symbolRef(p[0].symbol))
      var body: [KIRInstruction] = [.constValue(result: receiver, value: .symbolRef(p[0].symbol))]
      let result = arena.appendExpr(.unit)
      let thrown = method.2 ? arena.appendExpr(.unit) : nil
      body.append(.virtualCall(
        symbol: nil, callee: interner.intern(method.0), receiver: receiver, arguments: [],
        result: result, canThrow: method.2, thrownResult: thrown,
        dispatch: .itableDynamic(interfaceTypeID: listIteratorID, methodSlot: slot)))
      if let thrown { body.append(.storeGlobal(value: thrown, symbol: errorSymbol)) }
      body.append(.returnValue(result))
      fixture.function(Int32(100 + slot), method.0, p, body)
    }
    let error = arena.appendExpr(.unit)
    fixture.function(120, "lastError", [], [.loadGlobal(result: error, symbol: errorSymbol), .returnValue(error)])
    let p = fixture.param(2)
    let args = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
    var body: [KIRInstruction] = zip(args, p).map {
      .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
    }
    body.append(.storeGlobal(value: args[1], symbol: chosenSymbol))
    let address = arena.appendExpr(.unit)
    body.append(.constValue(result: address, value: .externSymbolAddress(interner.intern("linked.listIterator"))))
    _ = fixture.call("kk_object_register_itable_iface", [
      args[0], fixture.int(WasmRuntimeHelpers.stableNominalTypeID("kotlin.collections.List")), fixture.int(0),
    ], &body)
    _ = fixture.call("kk_object_register_itable_method", [
      args[0], fixture.int(0), fixture.int(5), address,
    ], &body)
    body.append(.returnValue(args[0]))
    fixture.function(121, "sourceList", p, body)
    let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
    let emission = try WasmEmitter().emitModule(
      module: module, interner: interner, symbols: symbols, types: nil, entrySymbol: nil,
      target: .wasmJS, diagnostics: nil)
    #expect(emission.stubbedCallees.isEmpty)
    let result = try runUnderNode(emission.bytes, script: """
      import fs from 'node:fs';
      const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
      const check=(ok,msg)=>{if(!ok)throw Error(msg)};
      const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
      const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n);
      const xs=e.array(3n);
      [10n,20n,30n].forEach((x,j)=>e.arraySet(xs,BigInt(j),x));
      const l=e.list(xs,3n),i=e.checked(l),b=v=>v===1n;
      const state=i=>[e.nextIndex(i),e.previousIndex(i),b(e.hasNext(i)),b(e.hasPrevious(i))].join(':');
      const err=f=>{f();const x=e.lastError();for(const name of ['NoSuchElementException','ConcurrentModificationException','IllegalStateException']){if(x&&b(e.isType(x,token('kotlin.'+name))))return name;}return x?'unexpected':'ok'};
      check(b(e.isType(i,token('kotlin.collections.ListIterator')))&&b(e.isType(i,token('kotlin.collections.Iterator'))),'typed ListIterator');
      const direct=e.direct(l),forward=e.forward(l);
      check(direct!==i&&forward!==i&&!b(e.isType(forward,token('kotlin.collections.ListIterator'))),'separate ordinary Iterator');
      console.log(state(i));
      console.log([e.next(i),e.next(i),state(i),e.previous(i),state(i)].join(':'));
      console.log([e.next(i),e.next(i),state(i),err(()=>e.next(i))].join(':'));
      console.log([e.previous(i),e.previous(i),e.previous(i),state(i),err(()=>e.previous(i))].join(':'));
      const empty=e.checked(e.empty());
      console.log([state(empty),err(()=>e.next(empty)),err(()=>e.previous(empty))].join(':'));
      const stale=e.direct(l);e.next(stale);e.add(l,40n);
      console.log([err(()=>e.previous(stale)),err(()=>e.next(stale))].join(':'));
      const view=e.subList(l,1n,3n),vi=e.checked(view);
      console.log([e.next(vi),e.next(vi),e.previous(vi),state(vi)].join(':'));
      e.add(l,50n);
      console.log([err(()=>e.previous(vi)),err(()=>e.next(vi))].join(':'));
      const raw=e.direct(l);
      check(e.rawnextIndex(raw)===0n&&e.rawpreviousIndex(raw)===-1n&&!b(e.rawhasPrevious(raw)),'raw cursor');
      const first=e.rawnext(raw);check(first===10n&&b(e.rawhasPrevious(raw))&&e.rawprevious(raw)===first,'raw reverse');
      for(const bad of [0n,-9223372036854775808n,9223372036854775807n,e.object(5n,42n),raw+1n]){
        check(e.rawnextIndex(bad)===0n&&e.rawpreviousIndex(bad)===-1n&&!b(e.rawhasPrevious(bad)),'foreign cursor');
        check(err(()=>e.rawprevious(bad))==='NoSuchElementException','foreign previous typed exhaustion');
      }
      const source=e.sourceList(e.object(3n,hash('UserList')),raw);
      check(e.checked(source)===raw&&e.lastError()===0n,'ordinary source List.listIterator override selected');
      check(e.next(raw)===10n,'override returned real cursor');
      """)
    let run = try #require(result)
    #expect(run.status == 0, Comment(rawValue: run.stderr))
    #expect(run.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
      0:-1:true:false
      10:20:2:1:true:true:20:1:0:true:true
      20:30:3:2:false:true:NoSuchElementException
      30:20:10:0:-1:true:false:NoSuchElementException
      0:-1:false:false:NoSuchElementException:NoSuchElementException
      ConcurrentModificationException:ConcurrentModificationException
      20:30:30:1:0:true:true
      ConcurrentModificationException:ConcurrentModificationException
      """)
  }
}
