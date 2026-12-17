@testable import CompilerBackend
@testable import CompilerCore
import Testing

extension WasmCodegenTests {
    @Test
    func receiverShimChecksPackageOwnerMemberAndArity() {
        func select(_ owner: [String], _ member: String, _ count: Int) -> String? {
            selectWasmReceiverShimWithLean(owner: owner, member: member, argumentCount: count)
        }
        for name in ["Lazy", "LazyImpl", "SynchronizedLazyImpl", "UnsafeLazyImpl"] {
            let owner = ["kotlin", name]
            #expect(select(owner, "getValue", 3) == "kk_lazy_get_value")
            #expect(select(owner, "getValue", 1) == nil)
            #expect(select(owner, "get", 1) == "kk_lazy_get_value")
            #expect(select(owner, "value", 1) == "kk_lazy_get_value")
            #expect(select(owner, "isInitialized", 1) == "kk_lazy_is_initialized")
            #expect(select(owner, "equals", 2) == nil)
        }
        for (name, count, helper) in [
            ("isSuccess", 1, "kk_runtime_result_is_success"),
            ("isFailure", 1, "kk_runtime_result_is_failure"),
            ("getOrNull", 1, "kk_runtime_result_value_or_null"),
            ("exceptionOrNull", 1, "kk_runtime_result_exception_or_null"),
            ("getOrThrow", 1, "kk_runtime_result_get_or_throw"),
            ("getOrDefault", 2, "kk_runtime_result_get_or_default"),
            ("equals", 2, "kk_runtime_result_equals"),
        ] {
            #expect(select(["kotlin", "Result"], name, count) == helper)
            #expect(select(["kotlin", "Result"], name, count - 1) == nil)
            #expect(select(["kotlin", "Result"], name, count + 1) == nil)
            #expect(select(["example", "Result"], name, count) == nil)
        }
        #expect(select(["kotlin.Lazy"], "get", 1) == nil)
        #expect(select(["kotlin", "collections", "Map"], "get", 1) == nil)
        #expect(select(["kotlin", "Result"], "value", 1) == nil)
    }

    @Test
    func receiverShimResolvesDeclaredClassFromArgumentType() {
        let types = TypeSystem()
        let symbols = SymbolTable()
        let context = WasmModuleContext(
            kir: KIRModule(files: [], arena: KIRArena()),
            interner: interner, symbols: symbols, types: types, isWASI: true
        )
        let name = interner.intern("Result")
        let owner = symbols.define(
            kind: .class, name: name, fqName: [interner.intern("kotlin"), name],
            declSite: nil, visibility: .public
        )
        let receiver = types.make(.classType(ClassType(classSymbol: owner)))
        context.helperIndexByName["kk_runtime_result_get_or_default/2"] = 42
        let resolution = context.resolveCallee(
            name: "getOrDefault", symbol: nil, argumentCount: 2, argumentTypes: [receiver, nil]
        )
        if case let .emittedHelper(index) = resolution {
            #expect(index == 42)
        } else {
            Issue.record("Expected the Kotlin Result helper")
        }
    }
}
