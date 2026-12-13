@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

extension TypeAliasConstructorInferenceTests {
    @Test func specializedSignatureRoutesBoundsAndReifiedIndices() throws {
        let (sema, symbols, types, _) = makeSemaModule()
        let classSymbol = SymbolID(rawValue: 100)
        let classParameters = (101 ... 104).map { SymbolID(rawValue: $0) }
        let constructorParameters = (105 ... 106).map { SymbolID(rawValue: $0) }
        let aliasParameters = (107 ... 108).map { SymbolID(rawValue: $0) }
        let classTypes = classParameters.map { types.make(.typeParam(TypeParamType(symbol: $0))) }
        let constructorTypes = constructorParameters.map { types.make(.typeParam(TypeParamType(symbol: $0))) }
        let aliasTypes = aliasParameters.map { types.make(.typeParam(TypeParamType(symbol: $0))) }
        let owner = types.make(.classType(ClassType(classSymbol: classSymbol, args: [
            .out(aliasTypes[1]), .invariant(types.stringType), .in(aliasTypes[1]), .invariant(aliasTypes[0]),
        ])))
        let alias = TypeAliasConstructorContext(typeParameterSymbols: aliasParameters, expandedType: owner)
        symbols.setTypeParameterUpperBounds([types.intType, types.booleanType], for: classParameters[0])
        symbols.setTypeParameterUpperBounds([types.nullableAnyType], for: constructorParameters[1])
        let original = FunctionSignature(
            parameterTypes: classTypes + constructorTypes,
            returnType: owner,
            typeParameterSymbols: classParameters + constructorParameters,
            reifiedTypeParameterIndices: [0, 4, 5],
            typeParameterUpperBoundsList: [
                [classTypes[1], types.intType], [types.anyType], [types.stringType, types.longType],
                [types.doubleType], [classTypes[3], classTypes[3]],
            ],
            classTypeParameterCount: classParameters.count
        )

        let signature = try #require(OverloadResolver().typeAliasConstructorSignature(alias, original: original, sema: sema))
        #expect(signature.parameterTypes == [aliasTypes[1], types.stringType, aliasTypes[1], aliasTypes[0]] + constructorTypes)
        #expect(signature.typeParameterSymbols == aliasParameters + constructorParameters)
        #expect(signature.classTypeParameterCount == aliasParameters.count)
        #expect(signature.typeParameterUpperBoundsList == [
            [types.doubleType], [types.stringType, types.intType, types.booleanType, types.longType],
            [aliasTypes[0], aliasTypes[0]], [],
        ])
        #expect(signature.reifiedTypeParameterIndices == [2, 3])
    }
}
