@testable import CompilerCore
import Testing

@Suite
struct CallableReferenceInferenceContextLeanTests {
    private let helpers = TypeCheckHelpers()
    private let inference = SymbolID(rawValue: 41)
    private let otherInference = SymbolID(rawValue: 42)
    private let rigid = SymbolID(rawValue: 43)
    private let nominal = SymbolID(rawValue: 44)
    private let sema = SemaModule(
        symbols: SymbolTable(), types: TypeSystem(), bindings: BindingTable(), diagnostics: DiagnosticEngine()
    )

    private var types: TypeSystem { sema.types }

    private var parameters: Set<SymbolID> { [inference, otherInference] }

    private func contains(_ type: TypeID) -> Bool {
        helpers.callableReferenceExpectedTypeHasInferenceParameters(type, inferenceParameters: parameters, sema: sema)
    }

    private func postponed(_ type: TypeID?) -> SymbolID? {
        helpers.postponedCallableReferenceReturnTypeParameter(type, inferenceParameters: parameters, sema: sema)
    }

    private func function(
        contexts: [TypeID] = [], receiver: TypeID? = nil, inputs: [TypeID] = [], result: TypeID
    ) -> TypeID {
        types.make(.functionType(FunctionType(
            contextReceivers: contexts, receiver: receiver, params: inputs, returnType: result
        )))
    }

    @Test
    func containmentFollowsProjectedAndEnclosingArgumentsButSkipsStarsAndCaptureBounds() {
        let variable = types.make(.typeParam(TypeParamType(symbol: inference, nullability: .nullable)))
        let capture = types.make(.typeParam(TypeParamType(
            symbol: inference, capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: variable)
        )))
        let star = types.make(.classType(ClassType(classSymbol: nominal, args: [.star])))
        let projected = types.make(.classType(ClassType(classSymbol: nominal, args: [.star, .out(variable)])))
        let enclosing = types.make(.classType(ClassType(classSymbol: nominal, enclosingTypeArgs: [.in(variable)])))
        let invariant = types.make(.classType(ClassType(classSymbol: nominal, args: [.invariant(variable)])))
        let classToken = types.make(.kClassType(KClassType(argument: variable)))
        #expect(!contains(star))
        #expect(!contains(capture))
        #expect(contains(projected))
        #expect(contains(enclosing))
        #expect(contains(invariant))
        #expect(contains(classToken))
        #expect(!contains(types.make(.typeParam(TypeParamType(symbol: rigid)))))
        #expect(!helpers.callableReferenceExpectedTypeHasInferenceParameters(
            variable, inferenceParameters: [], sema: sema
        ))
    }

    @Test
    func contextAndExtensionReceiversAndNestedIntersectionInputsBlockPostponement() {
        let variable = types.make(.typeParam(TypeParamType(symbol: inference)))
        let other = types.make(.typeParam(TypeParamType(symbol: otherInference, nullability: .nullable)))
        let intersection = types.make(.intersection([types.nullableNothingType, other]))
        let nested = function(inputs: [types.intType], result: intersection)
        #expect(contains(intersection))
        #expect(contains(function(contexts: [other], result: types.intType)))
        #expect(contains(function(receiver: other, result: types.intType)))
        #expect(contains(function(inputs: [nested, nested], result: types.intType)))
        #expect(postponed(function(contexts: [other], result: variable)) == nil)
        #expect(postponed(function(receiver: other, result: variable)) == nil)
        #expect(postponed(function(inputs: [nested, nested], result: variable)) == nil)
        #expect(postponed(function(result: intersection)) == nil)
        #expect(postponed(intersection) == nil)
    }

    @Test
    func onlyDirectReturnParameterCanBePostponedEvenWhenCaptured() {
        let variable = types.make(.typeParam(TypeParamType(symbol: inference, nullability: .nullable)))
        let capture = types.make(.typeParam(TypeParamType(
            symbol: inference, capture: CapturedTypeBounds(identity: 1, lower: types.nothingType, upper: variable)
        )))
        let star = types.make(.classType(ClassType(classSymbol: nominal, args: [.star])))
        let rigidReturn = types.make(.typeParam(TypeParamType(symbol: rigid)))
        #expect(contains(function(result: variable)))
        #expect(!contains(function(result: capture)))
        #expect(postponed(function(inputs: [star], result: variable)) == inference)
        #expect(postponed(function(receiver: capture, result: capture)) == inference)
        #expect(postponed(function(result: rigidReturn)) == nil)
        #expect(postponed(function(result: function(result: variable))) == nil)
        #expect(postponed(nil) == nil)
    }
}
