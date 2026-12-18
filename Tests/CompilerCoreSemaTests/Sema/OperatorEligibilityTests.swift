#if canImport(Testing)
@testable import CompilerCore
import Testing

struct OperatorEligibilityTests {
    private func param(defaulted: Bool = false, variadic: Bool = false) -> ValueParamDecl {
        ValueParamDecl(
            name: InternedString(rawValue: 0),
            type: nil,
            hasDefaultValue: defaulted,
            isVararg: variadic
        )
    }

    private func issue(
        _ name: String,
        _ params: [ValueParamDecl],
        member: Bool = true,
        ext: Bool = false,
        suspended: Bool = false
    ) -> String? {
        DeclarationPositionValidator.operatorEligibilityViolation(
            name: name,
            isMember: member,
            isExtension: ext,
            isSuspend: suspended,
            valueParams: params
        )
    }

    @Test func receiverChecksPrecedeParameterRules() {
        #expect(issue("plus", [], member: false) == "must be a member or an extension function")
        #expect(issue("plus", [param()], member: false, ext: true) == nil)
        #expect(issue("equals", [], member: false, ext: true) == "must be a member function")
        #expect(issue("equals", []) == "must override 'equals()' in Any")
        #expect(issue("equals", [param()]) == nil)
    }

    @Test func indexedSetChecksOnlyFinalParameterAfterMinimumArity() {
        let variadic = param(variadic: true)
        #expect(issue("set", [variadic]) == "must have at least 2 value parameters")
        #expect(issue("set", [variadic, param()]) == nil)
        #expect(issue("set", [param(), variadic]) == "last parameter must not have a default value or be a vararg")
        #expect(issue("get", []) == "must have at least 1 value parameter")
        #expect(issue("get", [variadic]) == nil)
    }

    @Test func delegateShapePrecedesArityAndSuspension() {
        let variadic = param(variadic: true)
        let defaulted = param(defaulted: true)
        #expect(issue("getValue", [variadic, defaulted], suspended: true) == "must not have varargs")
        #expect(issue("getValue", [defaulted, variadic]) == "must not have parameters with default values")
        #expect(issue("setValue", [param(defaulted: true, variadic: true)]) == "must not have parameters with default values")
        #expect(issue("setValue", [param(), param()], suspended: true) == "must have at least 3 value parameters")
        #expect(issue("getValue", [param(), param(), param()]) == "must have at most 2 value parameters")
        #expect(issue("provideDelegate", [param()]) == "must have exactly 2 value parameters")
        #expect(issue("provideDelegate", [param(), param()], suspended: true) == "must not be suspend")
        #expect(issue("setValue", [param(), param(), param()]) == nil)
        #expect(issue("setValue", [param(), param(), param(), param()]) == "must have at most 3 value parameters")
    }

    @Test func binaryArityPrecedesShapeAndComponentSuffixRemainsNumeric() {
        #expect(issue("contains", [param(variadic: true), param()]) == "must have a single value parameter")
        #expect(issue("component01", [param()]) == "must have no value parameters")
        #expect(issue("component0", []) == nil)
        #expect(!DeclarationPositionValidator.isLegalOperatorName("component"))
        #expect(!DeclarationPositionValidator.isLegalOperatorName("component1x"))
        #expect(issue("invoke", [param(variadic: true)]) == nil)
    }
}
#endif
