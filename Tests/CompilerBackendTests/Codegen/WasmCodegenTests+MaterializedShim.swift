@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func materializedShimProbePlanRejectsIneligibleSymbols() {
        #expect(LeanWasmMaterializedShim.probes(hasLinkPrefix: false, isImportedLibrary: true, innerName: "value").isEmpty)
        #expect(LeanWasmMaterializedShim.probes(hasLinkPrefix: true, isImportedLibrary: false, innerName: "value").isEmpty)
        #expect(LeanWasmMaterializedShim.probes(hasLinkPrefix: true, isImportedLibrary: true, innerName: nil).isEmpty)
        #expect(LeanWasmMaterializedShim.probes(hasLinkPrefix: true, isImportedLibrary: true, innerName: "__value").isEmpty)
        #expect(LeanWasmMaterializedShim.probes(hasLinkPrefix: true, isImportedLibrary: true, innerName: "value") == [
            .existingHelper, .stdlibIntrinsic, .linkNameShim, .innerNameShim, .memberThunk,
        ])
    }

    @Test
    func materializedShimStopsAfterTheWinningHelper() {
        let symbols = SymbolTable()
        let shortName = interner.intern("lazyOf")
        let symbol = symbols.define(
            kind: .function,
            name: shortName,
            fqName: [interner.intern("sample"), shortName],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary]
        )
        let name = "kk_fn_lazyOf_s1__sample"
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner,
            symbols: symbols,
            types: nil,
            isWASI: true
        )
        context.thrownGlobal = context.module.addGlobal(name: "$thrown")
        context.heapGlobal = context.module.addGlobal(name: "$heap")
        context.edgeHeadGlobal = context.module.addGlobal(name: "$typeEdges")
        context.dataEndGlobal = context.module.addGlobal(name: "$dataEnd")
        context.functionIndexBySymbol[symbol] = 42
        context.helperIndexByName["\(name)/1"] = 43
        symbols.setExternalLinkName("kk_string_length", for: symbol)
        func resolve() -> WasmModuleContext.CalleeResolution {
            context.resolveCallee(name: name, symbol: symbol, argumentCount: 1, argumentTypes: [nil])
        }

        if case let .emittedHelper(index) = resolve() {
            #expect(index == 43)
        } else {
            Issue.record("Expected the existing helper")
        }
        #expect(context.helperIndexByName == ["\(name)/1": 43])

        context.helperIndexByName.removeAll()
        if case let .emittedHelper(index) = resolve() {
            #expect(context.helperIndexByName["kk_string_length/1"] == index)
        } else {
            Issue.record("Expected the stdlib intrinsic")
        }
        #expect(context.helperIndexByName["kk_lazy_of/1"] == nil)

        symbols.setExternalLinkName(name, for: symbol)
        if case let .emittedHelper(index) = resolve() {
            #expect(context.helperIndexByName["kk_lazy_of/1"] == index)
        } else {
            Issue.record("Expected the demangled shim")
        }
    }

    @Test
    func materializedShimUsesTheMemberThunkArity() {
        let symbols = SymbolTable()
        let shortName = interner.intern("hashCode")
        let symbol = symbols.define(
            kind: .function,
            name: shortName,
            fqName: [interner.intern("kotlin"), interner.intern("Any"), shortName],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary]
        )
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner,
            symbols: symbols,
            types: nil,
            isWASI: true
        )
        context.functionIndexBySymbol[symbol] = 42
        let resolution = context.resolveCallee(
            name: "kk_fn_hashCode_s1__kotlin_Any", symbol: symbol, argumentCount: 0
        )
        if case let .emittedHelper(index) = resolution {
            #expect(context.helperIndexByName["__kk_wasm_identity_hash/1"] == index)
        } else {
            Issue.record("Expected the member thunk")
        }
        #expect(context.helperIndexByName["__kk_wasm_identity_hash/0"] == nil)
    }
}
