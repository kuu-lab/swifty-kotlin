@testable import CompilerCore
import Testing

struct FunctionValueBoxABITests {
    private let context = TypeID(rawValue: 1)
    private let receiver = TypeID(rawValue: 2)
    private let parameter = TypeID(rawValue: 3)
    private let concreteReturn = TypeID(rawValue: 4)
    private let expectedReturn = TypeID(rawValue: 5)

    private var box: FunctionType {
        FunctionType(
            contextReceivers: [context],
            receiver: receiver,
            params: [parameter],
            returnType: concreteReturn,
            isSuspend: true
        )
    }

    @Test func shapeMismatchesSkipTypeQueries() {
        let mismatches = [
            FunctionType(contextReceivers: [context], receiver: receiver, params: [parameter], returnType: expectedReturn),
            FunctionType(receiver: receiver, params: [parameter], returnType: expectedReturn, isSuspend: true),
            FunctionType(contextReceivers: [context], params: [parameter], returnType: expectedReturn, isSuspend: true),
            FunctionType(receiver: context, params: [receiver, parameter], returnType: expectedReturn, isSuspend: true),
            FunctionType(contextReceivers: [context], receiver: receiver, params: [], returnType: expectedReturn, isSuspend: true),
        ]

        for expected in mismatches {
            let canReuse = LeanBoxingDecisionPlanner.functionValueBoxSatisfiesExpectedABI(
                box,
                expected: expected,
                isErasedParameter: { _ in
                    Issue.record("Unexpected parameter lookup")
                    return false
                },
                isNonNullValueReturn: { _ in
                    Issue.record("Unexpected return lookup")
                    return false
                },
                boxedReturnType: { _, _ in
                    Issue.record("Unexpected return box lookup")
                    return nil
                }
            )
            #expect(!canReuse)
        }
    }

    @Test(arguments: [0, 1, 2])
    func scansContextReceiverAndParameterInOrder(mismatchIndex: Int) {
        var types = [context, receiver, parameter]
        types[mismatchIndex] = .invalid
        let expected = FunctionType(
            contextReceivers: [types[0]],
            receiver: types[1],
            params: [types[2]],
            returnType: expectedReturn,
            isSuspend: true
        )

        for erased in [false, true] {
            var queried: [TypeID] = []
            var returnQueried = false
            let canReuse = LeanBoxingDecisionPlanner.functionValueBoxSatisfiesExpectedABI(
                box,
                expected: expected,
                isErasedParameter: {
                    queried.append($0)
                    return erased && $0 == .invalid
                },
                isNonNullValueReturn: {
                    #expect($0 == concreteReturn)
                    returnQueried = true
                    return false
                },
                boxedReturnType: { _, _ in
                    Issue.record("Unexpected return box lookup")
                    return nil
                }
            )
            #expect(canReuse == erased)
            #expect(queried == (erased ? types : Array(types.prefix(mismatchIndex + 1))))
            #expect(returnQueried == erased)
        }
    }

    @Test(arguments: [false, true], [false, true])
    func onlyNonNullValuesQueryTheExistingReturnBoxPlanner(isNonNullValue: Bool, needsBox: Bool) {
        let expected = FunctionType(
            contextReceivers: [context],
            receiver: receiver,
            params: [parameter],
            returnType: expectedReturn,
            isSuspend: true
        )
        var boxQueried = false
        let canReuse = LeanBoxingDecisionPlanner.functionValueBoxSatisfiesExpectedABI(
            box,
            expected: expected,
            isErasedParameter: { _ in false },
            isNonNullValueReturn: {
                #expect($0 == concreteReturn)
                return isNonNullValue
            },
            boxedReturnType: {
                #expect($0 == concreteReturn)
                #expect($1 == expectedReturn)
                boxQueried = true
                return needsBox ? expectedReturn : nil
            }
        )
        #expect(boxQueried == isNonNullValue)
        #expect(canReuse == !(isNonNullValue && needsBox))
    }
}
