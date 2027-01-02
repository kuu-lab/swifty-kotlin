import Foundation
import Testing

@testable import CompilerBackend
@testable import CompilerCore

extension WasmCodegenTests {
    @Test func kCallableNameUsesExactTaggedAndBoxMetadata() throws {
        let arena = KIRArena(), type = TypeSystem().anyType
        let nameSymbol = SymbolID(rawValue: 900)
        let symbols = SymbolTable()
        let overrideName = "customName"
        let overrideSymbol = symbols.define(
            kind: .function, name: interner.intern(overrideName), fqName: [interner.intern(overrideName)],
            declSite: nil, visibility: .public, flags: [])
        symbols.setExternalLinkName("linked.custom.name", for: overrideSymbol)
        let value = arena.appendExpr(.unit)
        let override = makeFunction(
            symbol: overrideSymbol, name: overrideName,
            params: [KIRParameter(symbol: SymbolID(rawValue: 901), type: type)],
            body: [.loadGlobal(result: value, symbol: nameSymbol), .returnValue(value)])
        var fixture = WasmRuntimeKIRFixture(
            arena: arena, type: type, interner: interner,
            initialDeclarations: [arena.appendDecl(.global(KIRGlobal(symbol: nameSymbol, type: type))),
                                  arena.appendDecl(.function(override))], buildWrapper: makeFunction)
        let wrappers: [(String, String, Int)] = [
            ("functionBox", "__kk_kfunction_create", 6), ("constructorBox", "__kk_kconstructor_create", 7),
            ("propertyBox", "__kk_kproperty_stub_create", 2), ("runtime", "__kk_kcallable_is_runtime", 1), ("rawName", "__kk_kcallable_get_name", 1),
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
        let elementID = WasmRuntimeHelpers.stableNominalTypeID("kotlin.reflect.KCallable")
        let p = fixture.param(2)
        let a = p.map { arena.appendExpr(.symbolRef($0.symbol)) }
        var body: [KIRInstruction] = zip(a, p).map { .constValue(result: $0.0, value: .symbolRef($0.1.symbol)) }
        body.append(.storeGlobal(value: a[1], symbol: nameSymbol))
        let address = arena.appendExpr(.unit)
        body.append(.constValue(result: address, value: .externSymbolAddress(interner.intern("linked.custom.name"))))
        _ = fixture.call("kk_object_register_itable_iface", [a[0], fixture.int(elementID), fixture.int(0)], &body)
        _ = fixture.call("kk_object_register_itable_method", [a[0], fixture.int(0), fixture.int(7), address], &body)
        body.append(.returnValue(a[0]))
        fixture.function(50, "installOverride", p, body)
        let receiverParam = fixture.param(1)
        let receiver = arena.appendExpr(.symbolRef(receiverParam[0].symbol))
        let result = arena.appendExpr(.unit)
        fixture.function(51, "sourceName", receiverParam, [
            .constValue(result: receiver, value: .symbolRef(receiverParam[0].symbol)),
            .virtualCall(symbol: nil, callee: interner.intern("name"), receiver: receiver, arguments: [],
                         result: result, canThrow: false, thrownResult: nil,
                         dispatch: .itableDynamic(interfaceTypeID: elementID, methodSlot: 7)),
            .returnValue(result),
        ])
        let fnAddress = arena.appendExpr(.unit)
        var fnBody: [KIRInstruction] = [
            .constValue(result: fnAddress, value: .externSymbolAddress(interner.intern("linked.custom.name"))),
        ]
        let fn = fixture.call("kk_function_create_0", [fnAddress, fixture.int(0)], &fnBody)
        fnBody.append(.returnValue(fn))
        fixture.function(53, "functionValue", [], fnBody)
        for (i, text) in ["sample", "prop", "<init>", "custom", "retagged"].enumerated() {
            let nameKind = KIRExprKind.stringLiteral(interner.intern(text))
            let name = arena.appendExpr(nameKind)
            fixture.function(Int32(60 + i), "name" + String(i), [], [.constValue(result: name, value: nameKind), .returnValue(name)])
        }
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
            const z=0n,a=e.name0(),b=e.name1(),c=e.name2(),d=e.name3(),r=e.name4();
            const fn=e.functionBox(a,z,a,z,z,z),cons=e.constructorBox(c,z,a,z,1n,z,z),prop=e.propertyBox(b,a);
            check(e.rawName(fn)===a&&e.rawName(cons)===c&&e.rawName(prop)===b,'physical names');
            const f=e.functionValue(),p=e.functionValue(),ordinary=e.functionValue();
            check(e.rawName(f)===nil&&e.rawName(p)===nil,'untagged refs');
            check(e.tagFunction(f,a,a,z,4n)===f&&e.tagProperty(p,b,a,z)===p,'tag identity');
            check(e.rawName(f)===a&&e.rawName(p)===b&&e.rawName(ordinary)===nil,'exact tagged names');
            e.register(f,z,z,z,z,z,z,z,z);e.visibility(f,0n);
            check(e.rawName(f)===a,'ancillary metadata preserves name');
            e.register(ordinary,z,z,z,z,z,z,z,z);e.visibility(ordinary,0n);
            check(e.rawName(ordinary)===nil&&e.runtime(ordinary)===0n,'ancillary registration is not a tag');
            e.tagProperty(f,r,a,z);check(e.rawName(f)===r,'latest property tag');
            e.tagFunction(f,b,a,z,0n);check(e.rawName(f)===b,'latest function tag');
            e.tagFunction(fn,r,a,z,0n);check(e.rawName(fn)===r,'tag wins over physical name');
            e.tagFunction(fn,z,a,z,0n);check(e.rawName(fn)===z,'exact zero metadata name');
            e.tagFunction(fn,nil,a,z,0n);check(e.rawName(fn)===nil,'exact sentinel metadata name');
            const customID=hash('test.CustomKCallable');
            e.edge(customID,hash('kotlin.reflect.KCallable'));
            const custom=e.object(11n,customID);
            e.installOverride(custom,d);
            check(e.isType(custom,token('kotlin.reflect.KCallable'))===1n,'nominal source KCallable');
            check(e.runtime(custom)===0n&&e.rawName(custom)===nil&&e.sourceName(custom)===d,'source override remains virtual');
            for(const x of [0n,nil,e.object(11n,hash('test.Foreign'))])check(e.rawName(x)===nil,'no name for foreign receiver');
            check(e.rawName(cons)===c&&e.sourceName(custom)===d,'unrelated names preserved');
            console.log('ok');
            """)
        let run = try #require(raw)
        #expect(run.status == 0, Comment(rawValue: run.stderr))
        #expect(run.stdout == "ok\n")
    }

    @Test func kCallableNameRejectsInvalidArity() {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("__kk_kcallable_get_name", argumentCount: 1))
        for target in [TargetTriple.wasmJS, .wasmWASI] {
            let ctx = WasmModuleContext(kir: KIRModule(files: [], arena: KIRArena()), interner: interner,
                symbols: nil, types: nil, isWASI: target.isWASI, target: target)
            for arity in [0, 2] { _ = ctx.emittedHelperIndex(for: "__kk_kcallable_get_name", argumentCount: arity) }
            #expect(ctx.unresolvedCallees == [0, 2].map {
                WasmStubRecord(callee: "__kk_kcallable_get_name", argumentCount: $0, target: target, reason: .invalidArity)
            })
        }
    }
}
