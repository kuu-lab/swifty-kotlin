#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct TypeSubstitutionNoOpTests {
    @Test
    func unchangedFreeAndCapturedTypesFollowLeanTheorems() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 5)
        let other = SymbolID(rawValue: 6)
        let varID = TypeVarID(rawValue: 0)
        let variables = [parameter: varID]
        let capture = CapturedTypeBounds(identity: 7, lower: types.nothingType, upper: types.nullableAnyType)
        let nullabilities: [(Nullability, LeanSubstituteNullabilityPlanner.ParamNullability)] = [
            (.nonNull, .nonNull), (.nullable, .nullable), (.platformType, .platformType),
        ]
        for (swiftNullability, leanNullability) in nullabilities {
            let free = types.make(.typeParam(TypeParamType(symbol: other, nullability: swiftNullability)))
            let captured = types.make(.typeParam(TypeParamType(
                symbol: parameter, nullability: swiftNullability, capture: capture
            )))
            let mapped = types.make(.typeParam(TypeParamType(
                symbol: parameter, nullability: swiftNullability
            )))
            for concrete in [types.intType, types.makeNullable(types.intType)] {
                let replacement = [varID: concrete]
                let nullable = types.nullability(of: concrete) == .nullable
                #expect(LeanSubstituteNullabilityPlanner.decide(
                    hasCapture: false, hasEntry: false,
                    nullability: leanNullability, concreteNullable: nullable
                ) == .original)
                #expect(LeanSubstituteNullabilityPlanner.decide(
                    hasCapture: true, hasEntry: true,
                    nullability: leanNullability, concreteNullable: nullable
                ) == .original)
                #expect(LeanSubstituteNullabilityPlanner.decide(
                    hasCapture: true, hasEntry: false,
                    nullability: leanNullability, concreteNullable: nullable
                ) == .original)
                #expect(types.substituteTypeParameters(
                    in: free, substitution: replacement, typeVarBySymbol: variables
                ) == free)
                #expect(types.substituteTypeParameters(
                    in: captured, substitution: replacement, typeVarBySymbol: variables
                ) == captured)
                let mappedOutcome = LeanSubstituteNullabilityPlanner.decide(
                    hasCapture: false, hasEntry: true,
                    nullability: leanNullability, concreteNullable: nullable
                )
                let expected: TypeID = switch mappedOutcome {
                case .original: mapped
                case .wrapNullable: types.makeNullable(concrete)
                case .adjustToPlatform: types.withNullability(.platformType, for: concrete)
                case .useConcretePlain, .useConcreteNonNull: concrete
                }
                #expect(types.substituteTypeParameters(
                    in: mapped, substitution: replacement, typeVarBySymbol: variables
                ) == expected)
            }
        }
    }

    @Test
    func resolverTypeParameterSearchIncludesCapturedShapesWithoutChangingOrdinarySearch() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 5)
        let nominal = SymbolID(rawValue: 6)
        let free = types.make(.typeParam(TypeParamType(symbol: parameter)))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: parameter, capture: CapturedTypeBounds(
                identity: 7, lower: types.nothingType, upper: types.nullableAnyType
            )
        )))
        func shapes(_ leaf: TypeID) -> [TypeID] {
            [
                leaf,
                types.make(.classType(ClassType(classSymbol: nominal, args: [.invariant(leaf)]))),
                types.make(.classType(ClassType(classSymbol: nominal, args: [.out(leaf)]))),
                types.make(.classType(ClassType(classSymbol: nominal, args: [.star], enclosingTypeArgs: [.in(leaf)]))),
                types.makeKClassType(argument: leaf),
                types.make(.intersection([types.intType, leaf])),
                types.make(.functionType(FunctionType(contextReceivers: [leaf], params: [], returnType: types.intType))),
                types.make(.functionType(FunctionType(receiver: leaf, params: [], returnType: types.intType))),
                types.make(.functionType(FunctionType(params: [leaf], returnType: types.intType))),
                types.make(.functionType(FunctionType(params: [], returnType: leaf))),
            ]
        }
        for type in shapes(free) {
            #expect(types.typeContainsAnyTypeParam(type))
            #expect(types.typeContainsTypeParam(type, symbol: parameter))
            #expect(types.typeContainsAnyTypeParamIncludingCaptured(type))
        }
        for type in shapes(captured) {
            #expect(!types.typeContainsAnyTypeParam(type))
            #expect(!types.typeContainsTypeParam(type, symbol: parameter))
            #expect(types.typeContainsAnyTypeParamIncludingCaptured(type))
        }
        let starOnly = types.make(.classType(ClassType(classSymbol: nominal, args: [.star])))
        for type in [types.intType, starOnly] {
            #expect(!types.typeContainsAnyTypeParamIncludingCaptured(type))
        }
    }

    @Test
    func emptySubstitutionPreservesEveryCompositeAndNonemptyStillReplaces() {
        let types = TypeSystem()
        let parameter = SymbolID(rawValue: 5)
        let nominal = SymbolID(rawValue: 6)
        let varID = TypeVarID(rawValue: 0)
        let variables = [parameter: varID]
        let variable = types.make(.typeParam(TypeParamType(symbol: parameter, nullability: .nullable)))
        let projected = types.make(.classType(ClassType(
            classSymbol: nominal, args: [.out(variable), .star], enclosingTypeArgs: [.in(variable)]
        )))
        let token = types.make(.kClassType(KClassType(argument: variable)))
        let intersection = types.make(.intersection([token, projected]))
        let nested = types.make(.functionType(FunctionType(
            contextReceivers: [projected], receiver: variable, params: [token], returnType: intersection
        )))
        for type in [variable, projected, token, intersection, nested] {
            #expect(types.substituteTypeParameters(
                in: type, substitution: [:], typeVarBySymbol: variables
            ) == type)
            #expect(types.substituteTypeParameters(
                in: type, substitution: [varID: types.intType], typeVarBySymbol: [:]
            ) == type)
        }
        let substituted = types.substituteTypeParameters(
            in: nested, substitution: [varID: types.intType], typeVarBySymbol: variables
        )
        guard case let .functionType(function) = types.kind(of: substituted) else {
            Issue.record("Function substitution lost its shape")
            return
        }
        #expect(function.receiver == types.makeNullable(types.intType))
        #expect(substituted != nested)
    }
}
#endif
