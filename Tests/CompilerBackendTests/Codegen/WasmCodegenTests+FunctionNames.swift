@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension WasmCodegenTests {
    @Test
    func functionNameDemanglingMatchesSwiftDelimitersAndNumericGraphemes() {
        let stems = [
            "", "f", "foo_17", "__ctor_reflect_init_1601", "kk_closure_thunk_adapter_42",
            "foo__bar", "foo___bar", "foo_", "foo_\u{301}", "foo_s\u{301}",
            "て\u{3099}", "👩‍🔬", "\u{600}", "f\0g",
        ]
        let suffixes = [
            "", "_", "_s", "_12", "_s12", "_42_s009", "_s9x", "_s1_2", "_7x",
            "_٣", "_sⅧ²", "_s𐒠", "_½", "_1\u{FE0F}\u{20E3}", "_1\u{301}",
        ]
        let namespaces = ["", "__", "__pkg", "__pkg__nested", "___pkg", "__\u{301}", "__\0pkg"]
        for stem in stems {
            for suffix in suffixes {
                for namespace in namespaces {
                    let linkName = "kk_fn_\(stem)\(suffix)\(namespace)"
                    let actual = WasmModuleContext.demangleKkFnName(linkName).map { Array($0.utf8) }
                    let expected = legacyDemangle(linkName).map { Array($0.utf8) }
                    #expect(actual == expected, "\(linkName.debugDescription)")
                }
            }
        }
        #expect(WasmModuleContext.demangleKkFnName("kk_fn_\u{301}") == nil)
        #expect(WasmModuleContext.demangleKkFnName("kk_op_add") == nil)
        #expect(WasmModuleContext.demangleKkFnName("kk_fn___ctor_reflect_init_1601__pkg") == "__ctor_reflect_init_1601")
        #expect(WasmModuleContext.demangleKkFnName("kk_fn_kk_closure_thunk_adapter_42_sⅧ²__pkg") == "kk_closure_thunk_adapter_42")
        #expect(WasmModuleContext.demangleKkFnName("kk_fn_title_٣__pkg") == "title")
    }

    @Test
    func functionNameResolvesSyntheticDeclarationsAndExternHelpers() {
        let module = KIRModule(files: [], arena: KIRArena())
        let context = WasmModuleContext(kir: module, interner: interner, symbols: nil, types: nil, isWASI: true)
        context.functionIndexByNameArity["__ctor_reflect_init_1601/1"] = 9
        let resolution = context.resolveCallee(
            name: "kk_fn___ctor_reflect_init_1601_s٢__pkg", symbol: nil, argumentCount: 1
        )
        if case let .direct(index) = resolution {
            #expect(index == 9)
        } else {
            Issue.record("Expected the synthetic declaration to resolve directly")
        }

        let helper = context.externLinkNameHelper(forLinkName: "kk_fn_isInitialized_٣__kotlin")
        #expect(helper?.name == "kk_lazy_is_initialized")
        #expect(helper?.arity == 1)
        #expect(context.externLinkNameHelper(forLinkName: "kk_fn_isInitialized_s٣x__kotlin") == nil)
    }

    @Test
    func functionNameResolvesAndRunsWasmHelper() throws {
        let arena = KIRArena()
        let main = SymbolID(rawValue: 1)
        let text = arena.appendExpr(.unit)
        let needle = arena.appendExpr(.unit)
        let zero = arena.appendExpr(.unit)
        let index = arena.appendExpr(.unit)
        let output = arena.appendExpr(.unit)
        let address = arena.appendExpr(.unit)
        let body: [KIRInstruction] = [
            .constValue(result: text, value: .stringLiteral(interner.intern("xxneedle"))),
            .constValue(result: needle, value: .stringLiteral(interner.intern("needle"))),
            .constValue(result: zero, value: .intLiteral(0)),
            .constValue(result: address, value: .externSymbolAddress(interner.intern("kk_fn_isInitialized_s٣__kotlin"))),
            .call(symbol: nil, callee: interner.intern("kk_fn_indexOf$default_٣__kotlin"),
                  arguments: [text, needle, zero, zero, zero], result: index,
                  canThrow: false, thrownResult: nil),
            .call(symbol: nil, callee: interner.intern("kk_any_to_string"),
                  arguments: [index], result: output, canThrow: false, thrownResult: nil),
            println(interner.intern("__kk_println_raw"), output),
            .returnUnit,
        ]
        let function = makeFunction(symbol: main, name: "main", params: [], body: body)
        let declaration = arena.appendDecl(.function(function))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [declaration])], arena: arena)
        let bytes = try emit(module, entry: main)
        let names = String(decoding: bytes, as: UTF8.self)
        #expect(names.contains("$__kk_wasm_string_index_of"))
        #expect(names.contains("$kk_lazy_is_initialized"))
        if let run = try runUnderNode(bytes) {
            #expect(run.status == 0, "\(run.stderr)")
            #expect(run.stdout == "2\n")
        }
    }

    private func legacyDemangle(_ name: String) -> String? {
        guard name.hasPrefix("kk_fn_") else { return nil }
        var inner = String(name.dropFirst(6))
        if let range = inner.range(of: "__", options: .backwards) {
            inner = String(inner[..<range.lowerBound])
        }
        if let range = inner.range(of: "_s", options: .backwards),
           range.upperBound < inner.endIndex,
           inner[range.upperBound...].allSatisfy(\.isNumber)
        {
            return String(inner[..<range.lowerBound])
        }
        if !inner.hasPrefix("__"),
           let range = inner.range(of: "_", options: .backwards),
           range.upperBound < inner.endIndex,
           inner[range.upperBound...].allSatisfy(\.isNumber)
        {
            inner = String(inner[..<range.lowerBound])
        }
        return inner
    }
}
