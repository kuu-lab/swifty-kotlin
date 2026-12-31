@testable import CompilerCore
import Testing

extension VarianceCheckTests {
    @Test
    func aliasVarianceCopiesAllEdgesAndHonorsTheDepthBudget() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: Int32.min)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let nominal = SymbolID(rawValue: 11)
        types.setNominalTypeParameterVariances([.in, .out], for: nominal)
        func applied(_ args: [TypeArg]) -> TypeID {
            types.make(.classType(ClassType(classSymbol: nominal, args: args, nullability: .nonNull)))
        }
        func variance(_ type: TypeID, depth: Int = 8) -> TypeVariance? {
            LeanParser.aliasParameterVariance(symbol, in: type, types: types, maxDepth: depth)
        }

        let sink = applied([.invariant(parameter), .star])
        let source = applied([.star, .invariant(parameter)])
        #expect(variance(parameter, depth: 0) == .out)
        #expect(variance(sink, depth: 0) == .invariant)
        #expect(variance(sink, depth: 1) == .in)
        #expect(variance(source) == .out)
        #expect(variance(applied([.star, .star]), depth: 0) == nil)
        #expect(variance(applied([.out(parameter), .in(parameter)])) == .invariant)
        #expect(variance(applied([.in(sink), .out(source)])) == .out)
        #expect(variance(types.make(.intersection([sink, source]))) == .invariant)
        #expect(variance(types.make(.kClassType(KClassType(argument: parameter)))) == .out)

        let function = types.make(.functionType(FunctionType(
            contextReceivers: [source], receiver: parameter, params: [parameter], returnType: types.unitType
        )))
        #expect(variance(function) == .in)
        let mixed = types.make(.functionType(FunctionType(
            contextReceivers: [sink], receiver: parameter, params: [], returnType: types.unitType
        )))
        #expect(variance(mixed) == .invariant)
    }
}
