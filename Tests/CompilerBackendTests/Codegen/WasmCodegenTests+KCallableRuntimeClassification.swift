import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func kCallableRuntimePredicatePreservesSourceAnnotationOverride() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let annotationSymbol = SymbolID(rawValue: 900)
        let symbols = SymbolTable()
        let overrideName = "customAnnotations"
        let overrideSymbol = symbols.define(
            kind: .function, name: interner.intern(overrideName), fqName: [interner.intern(overrideName)],
            declSite: nil, visibility: .public, flags: [])
        symbols.setExternalLinkName("linked.custom.annotations", for: overrideSymbol)
        let value = arena.appendExpr(.unit)
        let override = makeFunction(
            symbol: overrideSymbol, name: overrideName,
            params: [KIRParameter(symbol: SymbolID(rawValue: 901), type: type)],
            body: [.loadGlobal(result: value, symbol: annotationSymbol), .returnValue(value)])
        var fixture = WasmRuntimeKIRFixture(
            arena: arena, type: type, interner: interner,
            initialDeclarations: [arena.appendDecl(.global(KIRGlobal(symbol: annotationSymbol, type: type))),
                                  arena.appendDecl(.function(override))], buildWrapper: makeFunction)
        let wrappers: [(String, String, Int)] = [
            ("functionBox", "__kk_kfunction_create", 6), ("constructorBox", "__kk_kconstructor_create", 7),
            ("propertyBox", "__kk_kproperty_stub_create", 2), ("runtime", "__kk_kcallable_is_runtime", 1),
            ("object", "kk_object_new", 2), ("array", "kk_array_new", 1),
            ("tagFunction", "kk_callable_ref_tag_kfunction", 5), ("tagProperty", "kk_callable_ref_tag_kproperty", 4),
            ("register", "__kk_kcallable_register", 9), ("visibility", "__kk_kcallable_set_visibility", 2),
            ("edge", "__kk_type_register_iface", 2), ("isType", "kk_op_is", 2),
        ]
        for (i, w) in wrappers.enumerated() {
            let p = fixture.param(w.2)
            let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(a, p).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = fixture.call(w.1, a, &body)
            body.append(.returnValue(result))
            fixture.function(Int32(10 + i), w.0, p, body)
        }
        let elementID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.reflect.KAnnotatedElement")
        let p = fixture.param(2)
        let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
        var body: [KIRInstruction] = zip(a, p).map { .constValue(result: $0.0, value: .symbolRef($0.1.symbol)) }
        body.append(.storeGlobal(value: a[1], symbol: annotationSymbol))
        let address = arena.appendExpr(.unit)
        body.append(.constValue(result: address, value: .externSymbolAddress(interner.intern("linked.custom.annotations"))))
        _ = fixture.call("kk_object_register_itable_iface", [a[0], fixture.int(elementID), fixture.int(0)], &body)
        _ = fixture.call("kk_object_register_itable_method", [a[0], fixture.int(0), fixture.int(0), address], &body)
        body.append(.returnValue(a[0]))
        fixture.function(50, "installOverride", p, body)
        let receiverParam = fixture.param(1)
        let receiver = arena.appendExpr(.symbolRef(receiverParam[0].symbol))
        let result = arena.appendExpr(.unit)
        fixture.function(51, "sourceAnnotations", receiverParam, [
            .constValue(result: receiver, value: .symbolRef(receiverParam[0].symbol)),
            .virtualCall(symbol: nil, callee: interner.intern("annotations"), receiver: receiver, arguments: [],
                         result: result, canThrow: false, thrownResult: nil,
                         dispatch: .itableDynamic(interfaceTypeID: elementID, methodSlot: 0)),
            .returnValue(result),
        ])
        let fnAddress = arena.appendExpr(.unit)
        var fnBody: [KIRInstruction] = [
            .constValue(result: fnAddress, value: .externSymbolAddress(interner.intern("linked.custom.annotations"))),
        ]
        let fn = fixture.call("kk_function_create_0", [fnAddress, fixture.int(0)], &fnBody)
        fnBody.append(.returnValue(fn))
        fixture.function(53, "functionValue", [], fnBody)
        let nameKind = KIRExprKind.stringLiteral(interner.intern("sample"))
        let name = arena.appendExpr(nameKind)
        fixture.function(52, "name", [], [.constValue(result: name, value: nameKind), .returnValue(name)])
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: fixture.declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: symbols, types: nil, entrySymbol: nil,
            target: .wasmJS, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        let raw = try runUnderNode(emission.bytes, script: """
            import fs from 'node:fs';
            const mod=await WebAssembly.compile(fs.readFileSync(process.argv[2]));
            const e=(await WebAssembly.instantiate(mod,{})).exports;
            const hash=s=>{let h=14695981039346656037n;for(const x of new TextEncoder().encode(s))h=BigInt.asUintN(64,(h^BigInt(x))*1099511628211n);return (h&((1n<<55n)-1n))||1n};
            const token=s=>BigInt.asIntN(64,(hash(s)<<9n)|6n), nil=-(1n<<63n);
            const check=(ok,msg)=>{if(!ok)throw Error(msg)};
            const name=e.name(), z=0n;
            const fn=e.functionBox(name,z,name,z,z,z), cons=e.constructorBox(name,z,name,z,1n,z,z);
            const prop=e.propertyBox(name,name);
            for(const x of [fn,cons,prop])check(x!==0n&&e.runtime(x)===1n,'explicit runtime callable boxes');
            const functionRef=e.functionValue(), propertyRef=e.functionValue(), ordinary=e.functionValue();
            check(e.runtime(functionRef)===0n&&e.runtime(propertyRef)===0n&&e.runtime(ordinary)===0n,'untagged function values');
            check(e.tagFunction(functionRef,name,name,z,z)===functionRef,'tag preserves invocable identity');
            check(e.tagProperty(propertyRef,name,name,z)===propertyRef,'property tag preserves invocable identity');
            check(e.runtime(functionRef)===1n&&e.runtime(propertyRef)===1n&&e.runtime(ordinary)===0n,'per-value callable tags');
            e.register(ordinary,z,z,z,z,z,z,z,z);e.visibility(ordinary,0n);
            check(e.runtime(ordinary)===0n,'ancillary metadata is not callable identity');
            const customID=hash('test.CustomKCallable');
            e.edge(customID,hash('kotlin.reflect.KCallable'));
            e.edge(hash('kotlin.reflect.KCallable'),hash('kotlin.reflect.KAnnotatedElement'));
            const custom=e.object(11n,customID), annotations=e.array(1n);
            e.installOverride(custom,annotations);
            check(e.isType(custom,token('kotlin.reflect.KCallable'))===1n,'nominal source KCallable');
            check(e.runtime(custom)===0n&&e.sourceAnnotations(custom)===annotations,'source override remains virtual');
            const foreign=e.object(11n,hash('test.Foreign'));
            for(const x of [0n,nil,9223372036854775807n,foreign,annotations,e.name(),fn+1n,e.object(2n,-9026n),e.object(4n,-9027n),e.object(4n,-9028n)])
              check(e.runtime(x)===0n,'reject non-runtime and undersized receivers');
            check(e.runtime(fn)===1n&&e.sourceAnnotations(custom)===annotations,'unchanged classification and override');
            console.log('ok');
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "ok\n")
    }

    @Test func kCallableRuntimePredicateRejectsInvalidArity() {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_kcallable_is_runtime", argumentCount: 1))
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let ctx = WasmModuleContext(kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            for arity in [0, 2] { _ = ctx.emittedHelperIndex(for: "__kk_kcallable_is_runtime", argumentCount: arity) }
            #expect(ctx.unresolvedCallees == [0, 2].map {
                WasmStubRecord(callee: "__kk_kcallable_is_runtime", argumentCount: $0, target: target, reason: .invalidArity)
            })
        }
    }
}
