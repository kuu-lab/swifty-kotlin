#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ObjectSuperConstructorLeanTests {

    @Test(arguments: [false, true])
    func namedObjectInitializerCallsExpectedSuperConstructor(useFallback: Bool) throws {
        let source = """
        open class Overloaded {
            constructor(value: Int) {}
            constructor(value: String) {}
            constructor(value: String, extra: Int) {}
        }
        open class Single
        object FromString : Overloaded("value")
        object FromInt : Overloaded(7)
        object FromSingle : Single()
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let names = ["FromString", "FromInt", "FromSingle"]
        let objects = try names.map { name in
            try #require(sema.symbols.lookup(fqName: [ctx.interner.intern(name)]))
        }
        let expected = try objects.map { object in
            try #require(sema.bindings.constructorDelegationCallBinding(for: object)?.chosenCallee)
        }
        #expect(sema.symbols.functionSignature(for: expected[0])?.parameterTypes == [sema.types.stringType])
        #expect(sema.symbols.functionSignature(for: expected[1])?.parameterTypes == [sema.types.intType])
        #expect(sema.symbols.functionSignature(for: expected[2])?.parameterTypes == [])

        if useFallback {
            let bindings = BindingTable()
            for (decl, symbol) in sema.bindings.declSymbols {
                bindings.bindDecl(decl, symbol: symbol)
            }
            for (expr, type) in sema.bindings.exprTypes {
                bindings.bindExprType(expr, type: type)
            }
            ctx.sema = SemaModule(
                symbols: sema.symbols,
                types: sema.types,
                bindings: bindings,
                diagnostics: sema.diagnostics,
                interner: ctx.interner
            )
        }
        try BuildKIRPhase().run(ctx)
        #expect(ctx.errorDiagnostics.isEmpty)
        let functions = findAllKIRFunctions(in: try #require(ctx.kir))
        for (object, constructor) in zip(objects, expected) {
            let initializerName = ctx.interner.intern("__object_lazy_init_\(object.rawValue)")
            let initializer = try #require(functions.first { $0.name == initializerName })
            let calls = initializer.body.compactMap { instruction -> SymbolID? in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction,
                      let symbol,
                      sema.symbols.symbol(symbol)?.kind == .constructor
                else { return nil }
                return symbol
            }
            #expect(calls == [constructor])
        }
    }
}
#endif
