@testable import CompilerCore
import Testing

@Suite
struct TypeVariableSearchLeanMigrationTests {
    @Test func findsVariablesInProjectedAndEnclosingTypeArguments() {
        let types = TypeSystem()
        let resolver = OverloadResolver()
        let parameter = SymbolID(rawValue: 1)
        let nominal = SymbolID(rawValue: 2)
        let mapping = [parameter: TypeVarID(rawValue: 0)]
        let variable = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: parameter,
            capture: CapturedTypeBounds(
                identity: 1, lower: types.nothingType, upper: variable, writeForbidden: true
            )
        )))
        let distinct = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 3))))
        let concrete = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star, .in(captured), .out(distinct)]
        )))
        let enclosing = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.star], enclosingTypeArgs: [.out(variable)]
        )))
        let reflective = types.makeKClassType(argument: enclosing)
        let intersection = types.make(.intersection([concrete, reflective]))

        let containing = [variable, enclosing, reflective, intersection] + [
            TypeArg.invariant(variable), .in(variable), .out(variable),
        ].map { types.make(.classType(ClassType(classSymbol: nominal, args: [$0]))) }
        for type in containing {
            #expect(resolver.containsTypeVariable(type, typeVarBySymbol: mapping, typeSystem: types))
        }
        for type in [captured, distinct, concrete, TypeID.invalid] {
            #expect(!resolver.containsTypeVariable(type, typeVarBySymbol: mapping, typeSystem: types))
        }
        #expect(!resolver.containsTypeVariable(intersection, typeVarBySymbol: [:], typeSystem: types))
    }

    @Test func findsVariablesInEveryFunctionTypePosition() {
        let types = TypeSystem()
        let resolver = OverloadResolver()
        let parameter = SymbolID(rawValue: 1)
        let mapping = [parameter: TypeVarID(rawValue: 0)]
        let variable = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let concrete = types.anyType
        let functions = [
            FunctionType(contextReceivers: [concrete, variable], params: [], returnType: concrete),
            FunctionType(receiver: variable, params: [], returnType: concrete),
            FunctionType(params: [], returnType: variable),
            FunctionType(params: [concrete, variable], returnType: concrete),
            FunctionType(params: [], returnType: concrete, throws: [concrete, variable]),
        ]
        for function in functions {
            let type = types.make(.functionType(function))
            #expect(resolver.containsTypeVariable(type, typeVarBySymbol: mapping, typeSystem: types))
        }
    }

    @Test func loadsNodesDepthFirstAndStopsAtTheFirstMatch() {
        let ids = (0 ..< 5).map { TypeID(rawValue: Int32($0)) }
        let nodes: [LeanParser.TypeVariableNode] = [
            .children([ids[1], ids[4]]),
            .children([ids[0], ids[2], ids[2], ids[3]]),
            .parameter(isMapped: true, isCaptured: true),
            .parameter(isMapped: true, isCaptured: false),
            .children([]),
        ]
        var visited: [TypeID] = []
        let result = LeanParser.containsTypeVariable(root: ids[0]) { type in
            visited.append(type)
            return nodes[Int(type.rawValue)]
        }
        #expect(result == true)
        #expect(visited == Array(ids.prefix(4)))
    }
}
