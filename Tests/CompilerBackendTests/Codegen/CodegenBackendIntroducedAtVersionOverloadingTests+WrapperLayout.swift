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
        """, includeStdlib: false)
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
    }
}
#endif
