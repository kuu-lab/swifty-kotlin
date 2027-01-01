@testable import CompilerBackend
import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func followsAllNominalTypeBranchesForIndependentQueriesUnderNodeWASI() throws {
        for name in ["__kk_type_register_super", "__kk_type_register_iface"] {
            #expect(WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 2))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 1))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(name, argumentCount: 3))
            #expect(!WasmRuntimeHelpers.isEmittedHelperName(String(name.dropFirst(2))))
        }
        guard nodePath() != nil else { return }
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        var body: [KIRInstruction] = []
        func integer(_ value: Int64) -> KIRExprID {
            let kind = KIRExprKind.intLiteral(value)
            let result = arena.appendExpr(kind)
            body.append(.constValue(result: result, value: kind))
            return result
        }
        func string(_ value: String) -> KIRExprID {
            let kind = KIRExprKind.stringLiteral(interner.intern(value))
            let result = arena.appendExpr(kind)
            body.append(.constValue(result: result, value: kind))
            return result
        }
        func id(_ name: String) -> Int64 {
            WasmRuntimeHelpers.stableNominalTypeID("test." + name)
        }
        func call(_ name: String, _ args: [KIRExprID]) -> KIRExprID {
            let result = arena.appendExpr(.unit)
            body.append(.call(symbol: nil, callee: interner.intern(name), arguments: args,
                              result: result, canThrow: false, thrownResult: nil))
            return result
        }
        func edge(_ helper: String, _ source: String, _ target: String) {
            _ = call(helper, [integer(id(source)), integer(id(target))])
        }
        edge("__kk_type_register_iface", "Left", "Top")
        edge("__kk_type_register_iface", "Right", "Top")
        edge("__kk_type_register_iface", "Leaf", "Left")
        edge("__kk_type_register_iface", "Leaf", "Right")
        edge("__kk_type_register_super", "Leaf", "Base")
        edge("__kk_type_register_super", "Leaf", "Base")
        // The valid source diamond stays separate from this graph-level
        // termination control (Kotlin itself rejects circular inheritance).
        edge("__kk_type_register_iface", "CycleA", "CycleB")
        edge("__kk_type_register_iface", "CycleB", "CycleA")
        let leaf = call("kk_object_new", [integer(0), integer(id("Leaf"))])
        let cyclic = call("kk_object_new", [integer(0), integer(id("CycleA"))])
        let queries: [(KIRExprID, String, Bool)] = [
            (leaf, "Leaf", true), (leaf, "Base", true), (leaf, "Left", true),
            (leaf, "Right", true), (leaf, "Top", true), (leaf, "Unrelated", false),
            (leaf, "Top", true), (leaf, "Left", true), (leaf, "Any", true),
            (cyclic, "CycleB", true), (cyclic, "Top", false), (cyclic, "CycleA", true),
            (cyclic, "Top", false),
        ]
        let printlnRaw = interner.intern("__kk_println_raw")
        for (index, query) in queries.enumerated() {
            let (receiver, target, succeeds) = query
            let token = integer(target == "Any" ? 1 : (id(target) << 9) | 6)
            let matches = call("kk_op_is", [receiver, token])
            let expected = integer(succeeds ? 1 : 0)
            let equal = Int32(100 + index * 2)
            let done = equal + 1
            body.append(.jumpIfEqual(lhs: matches, rhs: expected, target: equal))
            let missed = string("unexpected " + target)
            body.append(println(printlnRaw, missed))
            body.append(.jump(done))
            body.append(.label(equal))
            let correct = string(target)
            body.append(println(printlnRaw, correct))
            body.append(.label(done))
        }
        body.append(.returnUnit)
        let decl = arena.appendDecl(.function(makeFunction(symbol: main, name: "main", params: [], body: body)))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [decl])], arena: arena)
        let result = try runUnderNode(try emit(module, entry: main))
        let output = try #require(result)
        #expect(output.status == 0, "\(output.stderr)")
        #expect(output.stdout == "Leaf\nBase\nLeft\nRight\nTop\nUnrelated\nTop\nLeft\nAny\nCycleB\nTop\nCycleA\nTop\n")
    }

    @Test(arguments: [TargetTriple.wasmJS, .wasmWASI])
    func uuidConstructionRegistersCanonicalNominalTypeEdges(target: TargetTriple) throws {
        let arena = KIRArena()
        var declarations: [KIRDeclID] = []
        appendWasmRuntimeWrapperDeclarations([
            ("uuid", "__kk_uuid_fromLongs", 2),
            ("compare", "__kk_wasm_uuid_compare", 2),
            ("isType", "kk_op_is", 2),
        ], arena: arena, type: TypeSystem().anyType, interner: interner,
           declarations: &declarations, buildWrapper: makeFunction)
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena)
        let emission = try WasmEmitter().emitModule(module: module, interner: interner, symbols: nil,
            types: nil, entrySymbol: nil, target: target, diagnostics: nil)
        #expect(emission.stubbedCallees.isEmpty)
        guard emission.stubbedCallees.isEmpty, nodePath() != nil else { return }
        func token(_ name: String) -> Int64 {
            (WasmRuntimeHelpers.stableNominalTypeID(name) << 9) | 6
        }
        let script = """
            import fs from 'node:fs';
            import { WASI } from 'node:wasi';
            const wasi = \(target.isWASI) ? new WASI({version:'preview1',args:[],env:{}}) : null;
            const {instance} = await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),
                wasi ? {wasi_snapshot_preview1:wasi.wasiImport} : {});
            if (wasi) wasi.initialize(instance);
            const e=instance.exports, nil=e.uuid(0n,0n), other=e.uuid(0n,1n);
            const high=e.uuid(-9223372036854775808n,0n), belowHigh=e.uuid(9223372036854775807n,0n);
            const low=e.uuid(0n,-1n);
            console.log(nil===e.uuid(0n,0n));
            console.log(nil!==other);
            console.log(e.isType(nil,\(token("kotlin.uuid.Uuid"))n)===1n);
            console.log(e.isType(nil,\(token("kotlin.Comparable"))n)===1n);
            console.log(e.isType(nil,\(token("kotlin.String"))n)===1n);
            console.log(e.compare(nil,other).toString());
            console.log(e.compare(high,belowHigh).toString());
            console.log(e.compare(low,other).toString());
            console.log(e.compare(other,e.uuid(0n,1n)).toString());
            """
        let output = try #require(try runUnderNode(emission.bytes, script: script))
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        // Pinned Kotlin 2.4.20: NIL identity, nominal Comparable and
        // unsigned comparison of the two UUID words (not Long ordering).
        #expect(output.stdout == "true\ntrue\ntrue\ntrue\nfalse\n-1\n1\n1\n0\n")
    }
}
