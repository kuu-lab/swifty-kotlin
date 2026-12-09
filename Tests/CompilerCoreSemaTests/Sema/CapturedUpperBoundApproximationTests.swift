@testable import CompilerCore
import Testing

@Suite
struct CapturedUpperBoundApproximationTests {
    @Test func composesPositionsAcrossTypeKinds() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 0)
        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let unrelated = types.anyType

        func function(
            context: [TypeID] = [], receiver: TypeID? = nil, params: [TypeID] = [], result: TypeID
        ) -> TypeID {
            types.make(.functionType(FunctionType(
                contextReceivers: context, receiver: receiver, params: params, returnType: result
            )))
        }

        let input = function(params: [parameter], result: unrelated)
        let result = function(result: parameter)
        let doubleInput = function(params: [input], result: unrelated)
        let contextInput = function(context: [parameter], result: unrelated)
        let receiverInput = function(receiver: parameter, result: unrelated)
        let kClass = types.make(.kClassType(KClassType(argument: parameter)))
        let intersection = types.make(.intersection([result, doubleInput]))
        let mixedIntersection = types.make(.intersection([result, input]))

        for type in [parameter, result, doubleInput, intersection] {
            #expect(types.canApproximateCapturedUpperBound(in: type, parameter: symbol))
            #expect(!types.canApproximateCapturedUpperBound(in: type, parameter: symbol, position: .in))
        }
        for type in [input, contextInput, receiverInput] {
            #expect(!types.canApproximateCapturedUpperBound(in: type, parameter: symbol))
            #expect(types.canApproximateCapturedUpperBound(in: type, parameter: symbol, position: .in))
        }
        for type in [parameter, input, result, kClass] {
            #expect(!types.canApproximateCapturedUpperBound(in: type, parameter: symbol, position: .invariant))
        }
        #expect(!types.canApproximateCapturedUpperBound(in: kClass, parameter: symbol))
        #expect(!types.canApproximateCapturedUpperBound(in: mixedIntersection, parameter: symbol))
    }

    @Test func invalidProjectionOnlyBlocksItsContainingType() {
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 0)
        let nominal = SymbolID(rawValue: 1)
        types.setNominalTypeParameterVariances([.out, .out], for: nominal)

        let parameter = types.make(.typeParam(TypeParamType(symbol: symbol)))
        let other = types.make(.typeParam(TypeParamType(symbol: SymbolID(rawValue: 2))))
        let captured = types.make(.typeParam(TypeParamType(
            symbol: symbol,
            capture: CapturedTypeBounds(identity: 0, lower: types.nothingType, upper: parameter)
        )))
        func nominalType(_ first: TypeArg, _ second: TypeArg) -> TypeID {
            types.make(.classType(ClassType(classSymbol: nominal, args: [first, second])))
        }

        let invalidWithoutParameter = nominalType(.in(other), .star)
        let valid = nominalType(.invariant(parameter), .star)
        let invalidBesideParameter = nominalType(.in(other), .invariant(parameter))
        let invalidContainsParameter = nominalType(.in(parameter), .star)
        let nestedInvalidWithoutParameter = nominalType(.invariant(invalidWithoutParameter), .out(parameter))
        let capturedBesideInvalid = nominalType(.in(other), .invariant(captured))

        for type in [valid, invalidWithoutParameter, nestedInvalidWithoutParameter, capturedBesideInvalid] {
            #expect(types.canApproximateCapturedUpperBound(in: type, parameter: symbol))
        }
        for type in [invalidBesideParameter, invalidContainsParameter] {
            #expect(!types.canApproximateCapturedUpperBound(in: type, parameter: symbol))
        }
    }
}
