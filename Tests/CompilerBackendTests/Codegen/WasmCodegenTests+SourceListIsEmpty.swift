@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func sourceListIsEmptyUsesExistingListStorageAcrossViewsAndMutations() throws {
        #expect(WasmRuntimeHelpers.isEmittedHelperName("kk_list_is_empty", argumentCount: 1))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_list_is_empty", argumentCount: 0))
        #expect(!WasmRuntimeHelpers.isEmittedHelperName("kk_list_is_empty", argumentCount: 2))
        let arena = KIRArena(), type = TypeSystem().anyType
        let wrappers: [(name: String, callee: String, arity: Int, canThrow: Bool)] = [
            ("empty", "kk_list_is_empty", 1, false),
            ("internalEmpty", "__kk_list_is_empty", 1, false),
            ("size", "__kk_list_size", 1, false),
            ("array", "kk_array_new", 1, false),
            ("arraySet", "kk_array_set", 3, false),
            ("listOf", "__kk_list_of", 2, false),
            ("mutable", "__kk_array_list_of", 2, false),
            ("clear", "__kk_mutable_list_clear_checked", 1, true),
            ("add", "__kk_mutable_list_add", 2, true),
            ("view", "kk_list_subList", 3, true),
        ]
        let declarations = wrappers.enumerated().map { index, wrapper in
            let params = (0..<wrapper.arity).map {
                KIRParameter(symbol: SymbolID(rawValue: Int32(100 + $0)), type: type)
            }
            let args = params.map { arena.appendExpr(.symbolRef($0.symbol)) }
            var body: [KIRInstruction] = zip(args, params).map {
                .constValue(result: $0.0, value: .symbolRef($0.1.symbol))
            }
            let result = arena.appendExpr(.unit)
            body.append(.call(
                callee: interner.intern(wrapper.callee), arguments: args, result: result,
                canThrow: wrapper.canThrow, thrownResult: wrapper.canThrow ? arena.appendExpr(.unit) : nil
            ))
            body.append(.returnValue(result))
            return arena.appendDecl(.function(makeFunction(
                symbol: SymbolID(rawValue: Int32(index + 1)),
                name: wrapper.name, params: params, body: body
            )))
        }
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: declarations)], arena: arena
        )
        let emission = try WasmEmitter().emitModule(
            module: module, interner: interner, symbols: nil, types: nil,
            entrySymbol: nil, target: .wasmJS, diagnostics: nil
        )
        #expect(emission.stubbedCallees.isEmpty)
        guard nodePath() != nil else { return }
        let run = try runUnderNode(emission.bytes, script: """
        import fs from "node:fs";
        const e=(await WebAssembly.instantiate(fs.readFileSync(process.argv[2]),{})).instance.exports;
        const a=e.array(3n);
        for(let i=0n;i<3n;i++) e.arraySet(a,i,i===1n?-(1n<<63n):7n+i);
        const b=e.array(0n), ro=e.listOf(a,3n), empty=e.listOf(b,0n),
              mut=e.mutable(a,3n), mutableEmpty=e.mutable(b,0n);
        function report(list) {
          console.log([e.empty(list)===1n,e.internalEmpty(list)===1n,e.size(list)].join(","));
        }
        for(const list of [empty,ro,mutableEmpty,mut]) report(list);
        for(const [from,to] of [[0n,0n],[0n,3n],[1n,2n],[3n,3n]]) report(e.view(ro,from,to));
        e.add(mutableEmpty,99n);report(mutableEmpty);
        e.clear(mut);report(mut);
        """)
        let output = try #require(run)
        #expect(output.status == 0, Comment(rawValue: output.stderr))
        #expect(output.stdout.trimmingCharacters(in: .whitespacesAndNewlines) == """
        true,true,0
        false,false,3
        true,true,0
        false,false,3
        true,true,0
        false,false,3
        false,false,1
        true,true,0
        false,false,1
        true,true,0
        """)
    }
}
