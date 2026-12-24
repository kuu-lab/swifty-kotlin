@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {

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
    @Test
    func collectionShimRequiresTheDeclaredReceiverLayout() {
        let symbols = SymbolTable()
        let types = TypeSystem()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner,
            symbols: symbols,
            types: types,
            isWASI: true
        )
        context.thrownGlobal = context.module.addGlobal(name: "$thrown")
        context.heapGlobal = context.module.addGlobal(name: "$heap")
        context.edgeHeadGlobal = context.module.addGlobal(name: "$typeEdges")
        context.dataEndGlobal = context.module.addGlobal(name: "$dataEnd")

        func receiver(_ path: [String]) -> TypeID {
            let name = path.map(interner.intern)
            let symbol = symbols.define(kind: .class, name: name.last!, fqName: name, declSite: nil, visibility: .public)
            return types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        }
        let array = receiver(["kotlin", "ByteArray"])
        let list = receiver(["kotlin", "collections", "List"])
        let set = receiver(["kotlin", "collections", "Set"])
        let unrelated = receiver(["sample", "List"])
        func check(_ name: String, receiver: TypeID, argumentCount: Int = 1, result: TypeID? = nil, helper: String?) {
            let shortName = interner.intern(name)
            let symbol = symbols.define(
                kind: .function, name: shortName, fqName: ["kotlin", "collections"].map(interner.intern) + [shortName],
                declSite: nil, visibility: .public, flags: [.importedLibrary]
            )
            let link = "kk_fn_\(name)_\(symbol.rawValue)__sample"
            symbols.setExternalLinkName(link, for: symbol)
            symbols.setFunctionSignature(FunctionSignature(
                receiverType: receiver,
                parameterTypes: Array(repeating: types.intType, count: argumentCount - 1),
                returnType: result ?? types.booleanType
            ), for: symbol)
            context.functionIndexBySymbol[symbol] = 42
            let resolved = context.resolveCallee(name: link, symbol: symbol, argumentCount: argumentCount)
            switch (resolved, helper) {
            case let (.direct(index), nil):
                #expect(index == 42)
            case let (.emittedHelper(index), .some(helper)):
                #expect(context.helperIndexByName["\(helper)/\(argumentCount)"] == index)
            default:
                Issue.record("Unexpected route for \(name) on \(receiver)")
            }
        }

        check("isEmpty", receiver: array, helper: nil)
        check("isEmpty", receiver: unrelated, helper: nil)
        check("isEmpty", receiver: list, helper: "__kk_list_is_empty")
        check("indexOf", receiver: array, argumentCount: 2, result: types.intType, helper: nil)
        check("indexOf", receiver: list, argumentCount: 2, result: types.intType, helper: "__kk_list_index_of")
        check("lastIndexOf", receiver: array, argumentCount: 2, result: types.intType, helper: nil)
        check("lastIndexOf", receiver: list, argumentCount: 2, result: types.intType, helper: "__kk_list_last_index_of")
        check("contains", receiver: array, argumentCount: 2, helper: nil)
        check("contains", receiver: list, argumentCount: 2, helper: "__kk_set_contains")
        check("isEmpty", receiver: set, helper: "__kk_list_is_empty")
        check("contains", receiver: set, argumentCount: 2, helper: "__kk_set_contains")
        check("toList", receiver: array, result: list, helper: "__kk_byteArray_toList")
        check("toList", receiver: list, result: list, helper: "__kk_list_to_list")
    }

}
