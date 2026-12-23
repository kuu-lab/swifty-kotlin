@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OverloadCandidateBoundEvidenceTests {
    @Test(arguments: [false, true])
    func probeAndResolveReadDependentBoundsFromEitherRepresentation(storedOnly: Bool) throws {
        let ctx = makeContextFromSource("""
        interface Producer<out E>
        @Suppress("UNCHECKED_CAST", "KSWIFTK-SEMA-UNCHECKED-CAST")
        fun <T, M : Producer<T>> takeProjected(value: M): T = value as T
        """, includeStdlib: false)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError)

        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let function = try #require(ctx.symbol("takeProjected"))
        let declared = try #require(symbols.functionSignature(for: function))
        let typeParameter = try #require(declared.typeParameterSymbols.first)
        let dependentParameter = try #require(declared.typeParameterSymbols.last)
        let bound = try #require(declared.typeParameterUpperBoundsList.last?.first)
        symbols.setTypeParameterUpperBounds(storedOnly ? [bound] : [], for: dependentParameter)
        let signature = FunctionSignature(
            parameterTypes: declared.parameterTypes,
            returnType: declared.returnType,
            valueParameterSymbols: declared.valueParameterSymbols,
            typeParameterSymbols: declared.typeParameterSymbols,
            typeParameterUpperBoundsList: storedOnly ? [] : declared.typeParameterUpperBoundsList
        )
        symbols.setFunctionSignature(signature, for: function)

        let owner = try #require(ctx.symbol("Producer"))
        let projected = sema.types.make(.classType(ClassType(
            classSymbol: owner, args: [.out(sema.types.stringType)], nullability: .nonNull
        )))
        let typeVariables = sema.types.makeTypeVarBySymbol(signature.typeParameterSymbols)
        let resultVariable = try #require(typeVariables[typeParameter])
        let dependentVariable = try #require(typeVariables[dependentParameter])
        let resolver = OverloadResolver()
        let prechecked = resolver.probeArgumentTypeSubstitution(
            signature: signature, typeVarBySymbol: typeVariables,
            knownArgumentTypes: [0: projected], typeSystem: sema.types
        )
        #expect(prechecked[resultVariable] == sema.types.stringType)
        #expect(prechecked[dependentVariable] == projected)

        let resolved = resolver.resolveCall(
            candidates: [function],
            call: CallExpr(range: makeRange(start: 0, end: 1), calleeName: ctx.interner.intern("takeProjected"),
                           args: [CallArg(type: projected)]),
            expectedType: nil, ctx: sema
        )
        #expect(resolved.chosenCallee == function)
        #expect(resolved.diagnostic == nil)
        #expect(resolved.substitutedTypeArguments[resultVariable] == sema.types.stringType)
        #expect(resolved.substitutedTypeArguments[dependentVariable] == projected)
    }
}
