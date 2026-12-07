@testable import CompilerCore
import Testing

extension VarianceCheckTests {
    @Test
    func aliasPositionsAtStructuralDepthLimit() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 1)
        let otherParameter = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 2))))
        let occurrence = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let limit = DataFlowSemaPhase.maxStructuralRecursionDepth
        let atLimit = (0..<limit).reduce(occurrence) { type, _ in
            types.makeKClassType(argument: type)
        }
        let beyondLimit = types.makeKClassType(argument: atLimit)
        let absentBeyondLimit = (0...limit).reduce(otherParameter) { type, _ in
            types.makeKClassType(argument: type)
        }

        #expect(LeanParser.aliasParameterVariance(parameter, in: occurrence, types: types, maxDepth: 0) == .out)
        #expect(LeanParser.aliasParameterVariance(parameter, in: atLimit, types: types, maxDepth: limit) == .out)
        #expect(LeanParser.aliasParameterVariance(parameter, in: beyondLimit, types: types, maxDepth: limit) == .invariant)
        #expect(LeanParser.aliasParameterVariance(parameter, in: absentBeyondLimit, types: types, maxDepth: limit) == .invariant)
    }

    @Test
    func aliasStarProjectionHasNoChildAtDepthLimit() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 1)
        let nominal = SymbolID(rawValue: 2)
        let star = types.make(.classType(ClassType(classSymbol: nominal, args: [.star])))
        let occurrence = types.make(.typeParam(TypeParamType(symbol: parameter)))
        types.setNominalTypeParameterVariances([.in, .in], for: nominal)
        let projected = types.make(.classType(ClassType(classSymbol: nominal, args: [.star, .out(occurrence)])))

        #expect(LeanParser.aliasParameterVariance(parameter, in: star, types: types, maxDepth: 0) == nil)
        #expect(LeanParser.aliasParameterVariance(parameter, in: projected, types: types, maxDepth: 1) == .out)
    }

    @Test
    func aliasIntersectionCombinesReceiverAndResultPositions() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 1)
        let occurrence = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let otherParameter = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 2))))
        let extensionFunction = types.make(.functionType(FunctionType(
            receiver: occurrence, params: [], returnType: otherParameter
        )))
        let contextFunction = types.make(.functionType(FunctionType(
            contextReceivers: [occurrence], params: [], returnType: otherParameter
        )))
        let inputsOnly = types.make(.intersection([extensionFunction, contextFunction]))
        let bothPositions = types.make(.intersection([extensionFunction, occurrence]))

        #expect(LeanParser.aliasParameterVariance(parameter, in: extensionFunction, types: types, maxDepth: 1) == .in)
        #expect(LeanParser.aliasParameterVariance(parameter, in: contextFunction, types: types, maxDepth: 1) == .in)
        #expect(LeanParser.aliasParameterVariance(parameter, in: inputsOnly, types: types, maxDepth: 2) == .in)
        #expect(LeanParser.aliasParameterVariance(parameter, in: bothPositions, types: types, maxDepth: 2) == .invariant)
    }
}
