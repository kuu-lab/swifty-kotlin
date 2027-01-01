@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test(arguments: [false, true])
    func materializedShortNameKeepsSelectedReplaceOverload(useChar: Bool) {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: types, isWASI: true
        )
        let symbol = symbols.define(
            kind: .function, name: interner.intern("replace"),
            fqName: ["kotlin", "text", "replace"].map(interner.intern),
            declSite: nil, visibility: .public, flags: [.importedLibrary]
        )
        let link = "kk_fn_replace_36303__sample"
        let parameter = useChar ? types.charType : types.stringType
        symbols.setExternalLinkName(link, for: symbol)
        symbols.setFunctionSignature(FunctionSignature(
            receiverType: types.stringType,
            parameterTypes: [parameter, parameter, types.booleanType],
            returnType: types.stringType
        ), for: symbol)
        let helper = useChar ? "__kk_wasm_string_replace_char" : "__kk_wasm_string_replace"
        context.functionIndexBySymbol[symbol] = 41
        context.functionIndexByNameArity["\(link)/4"] = 41
        context.helperIndexByName["\(helper)/4"] = 42
        for name in ["replace", link] {
            let result = context.resolveCallee(name: name, symbol: symbol, argumentCount: 4)
            guard case let .emittedHelper(index) = result else {
                Issue.record("Expected \(name) to select \(helper)")
                continue
            }
            #expect(index == 42)
        }
        func expectBody(_ name: String, arity: Int = 4) {
            let result = context.resolveCallee(name: name, symbol: symbol, argumentCount: arity)
            guard case let .direct(index) = result else {
                Issue.record("Unexpected shortcut for \(name)/\(arity)")
                return
            }
            #expect(index == 41)
        }
        expectBody("replace$default", arity: 5)
        expectBody("replaceFirst")
        expectBody("replace", arity: 3)
        context.functionIndexByNameArity["\(link)/4"] = 77
        expectBody("replace")
        context.functionIndexByNameArity.removeAll()
        expectBody("replace")
        let stale = "kk_fn_replaceFirst_36303__sample"
        symbols.setExternalLinkName(stale, for: symbol)
        context.functionIndexByNameArity["\(stale)/4"] = 41
        expectBody("replace")
    }

    @Test(arguments: [false, true])
    func materializedShortNamePreservesUserDeclarations(imported: Bool) {
        let symbols = SymbolTable()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: nil, isWASI: true
        )
        let symbol = symbols.define(
            kind: .function, name: interner.intern("lazyOf"),
            fqName: [imported ? "sample" : "kotlin", "lazyOf"].map(interner.intern),
            declSite: nil, visibility: .public, flags: imported ? [.importedLibrary] : []
        )
        let link = "kk_fn_lazyOf_7__sample"
        symbols.setExternalLinkName(link, for: symbol)
        context.functionIndexBySymbol[symbol] = 41
        context.functionIndexByNameArity["\(link)/1"] = 41
        context.helperIndexByName["kk_lazy_of/1"] = 42
        let result = context.resolveCallee(name: "lazyOf", symbol: symbol, argumentCount: 1, argumentTypes: [nil])
        guard case let .direct(index) = result else {
            Issue.record("Expected the user-defined body")
            return
        }
        #expect(index == 41)
    }
}
