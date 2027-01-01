#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension CodegenBackendIntroducedAtVersionOverloadingTests {
    @Test
    func reifiedMemberWrapperProjectsUnevenMetadata() throws {
        let context = try kirContext(from: """
        @file:OptIn(ExperimentalVersionOverloading::class)

        class WrapperHost {
            inline fun <reified T, reified U> format(
                value: String = "O",
                @IntroducedAt("1") suffix: String = "K",
                transform: (String) -> String,
            ): String = transform(value + suffix)
        }
        """, bundledStdlibFiles: ["kotlin/IntroducedAt.kt", "kotlin/ExperimentalVersionOverloading.kt"])
        let sema = try #require(context.sema)
        let module = try #require(context.kir)
        let name = context.interner.intern("format")
        let originals = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration, function.name == name else { return nil }
            return function
        }
        let original = try #require(originals.first)
        let signature = try #require(sema.symbols.functionSignature(for: original.symbol))
        let typeParameter = try #require(signature.typeParameterSymbols.first)
        try #require(original.params.count == 8)
        try #require(signature.parameterTypes.count == 3)
        try #require(signature.valueParameterSymbols.count == 3)

        sema.symbols.setFunctionSignature(FunctionSignature(
            receiverType: signature.receiverType,
            parameterTypes: signature.parameterTypes,
            returnType: signature.returnType,
            valueParameterSymbols: signature.valueParameterSymbols,
            valueParameterUnsafeVarianceTypeParameterSymbols: [[typeParameter]],
            valueParameterHasDefaultValues: [true, true],
            valueParameterIsVararg: [false, false, true, true],
            valueParameterAllowsNonLocalReturn: [false, false, true],
            hasExplicitInlineParameterMetadata: false,
            typeParameterSymbols: signature.typeParameterSymbols,
            reifiedTypeParameterIndices: signature.reifiedTypeParameterIndices
        ), for: original.symbol)

        try IntroducedAtVersionOverloadingLoweringPass().run(
            module: module,
            ctx: makeKIRContext(from: context, sema: sema)
        )
        let wrappers = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  function.name == name,
                  function.symbol != original.symbol
            else { return nil }
            return function
        }
        #expect(wrappers.count == 1)
        let wrapper = try #require(wrappers.first)
        let wrapperSignature = try #require(sema.symbols.functionSignature(for: wrapper.symbol))

        #expect(wrapper.params.map(\.symbol) == [0, 1, 3, 4, 5, 6, 7].map { original.params[$0].symbol })
        #expect(wrapperSignature.parameterTypes == [signature.parameterTypes[0], signature.parameterTypes[2]])
        #expect(wrapperSignature.valueParameterSymbols == [signature.valueParameterSymbols[0], signature.valueParameterSymbols[2]])
        #expect(wrapperSignature.valueParameterUnsafeVarianceTypeParameterSymbols == [[typeParameter]])
        #expect(wrapperSignature.valueParameterHasDefaultValues == [true, false])
        #expect(wrapperSignature.valueParameterIsVararg == [false, true])
        #expect(wrapperSignature.valueParameterAllowsNonLocalReturn == [false, true])
        #expect(!wrapperSignature.hasExplicitInlineParameterMetadata)
        #expect(wrapperSignature.reifiedTypeParameterIndices == signature.reifiedTypeParameterIndices)

        // Both generated routes forward the same declaration parameters and typed omitted value.
        let sourceStub = SyntheticSymbolScheme.defaultStubSymbol(for: original.symbol)
        let wrapperStub = try #require(module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration,
                  function.symbol == SyntheticSymbolScheme.defaultStubSymbol(for: wrapper.symbol)
            else { return nil }
            return function
        }.first)
        var expected: [KIRExprKind?] = original.params.map { .symbolRef($0.symbol) }
        expected[2] = .intLiteral(0)
        for route in [wrapper, wrapperStub] {
            let args = try #require(route.body.compactMap { instruction -> [KIRExprID]? in
                guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                      symbol == sourceStub else { return nil }
                return arguments
            }.first)
            try #require(args.count == original.params.count + 1)
            #expect(args.dropLast().map(module.arena.expr) == expected)
            #expect(module.arena.exprType(args[2]) == signature.parameterTypes[1])
            let mask = try #require(args.last)
            if route.symbol == wrapper.symbol {
                #expect(module.arena.expr(mask) == .intLiteral(2))
            } else {
                let incoming = try #require(wrapperStub.params.last)
                let combinedArgs = try #require(route.body.compactMap { instruction -> [KIRExprID]? in
                    guard case let .call(_, _, arguments, result, _, _, _, _) = instruction,
                          result == mask else { return nil }
                    return arguments
                }.first)
                #expect(combinedArgs.map(module.arena.expr) == [.symbolRef(incoming.symbol), .intLiteral(2)])
            }
        }
    }
}
#endif
