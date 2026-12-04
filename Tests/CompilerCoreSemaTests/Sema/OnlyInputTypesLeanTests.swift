@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct OnlyInputTypesLeanTests {
    @Test
    func bothOperandOrdersAndEqualityConstraintsWitnessExactIDs() {
        let first = TypeVarID(rawValue: 7)
        let second = TypeVarID(rawValue: -1)
        let firstType = TypeID(rawValue: 7)
        let secondType = TypeID(rawValue: Int32.max)
        let required = [(variable: first, inferred: firstType), (variable: second, inferred: secondType)]
        let right = VariableConstraint(kind: .equal, left: .variable(first), right: .type(firstType))
        let left = VariableConstraint(kind: .equal, left: .type(secondType), right: .variable(second))

        #expect(LeanParser.satisfiesOnlyInputTypes(required: required, inputConstraints: [right, left]) == true)
        #expect(LeanParser.satisfiesOnlyInputTypes(required: required, inputConstraints: [right]) == false)
        #expect(LeanParser.satisfiesOnlyInputTypes(required: required, inputConstraints: [
            right,
            VariableConstraint(kind: .subtype, left: .type(secondType), right: .variable(first)),
            VariableConstraint(kind: .supertype, left: .variable(second), right: .type(firstType)),
            VariableConstraint(kind: .equal, left: .variable(second), right: .variable(TypeVarID(rawValue: secondType.rawValue))),
            VariableConstraint(kind: .equal, left: .type(TypeID(rawValue: second.rawValue)), right: .type(secondType)),
        ]) == false)
    }

    private static let annotation = """
    package kotlin.internal
    annotation class OnlyInputTypes
    """

    @Test
    func rejectsCommonSupertypeInferredFromDifferentInputs() throws {
        let ctx = try semaContext(from: [Self.annotation, """
        import kotlin.internal.OnlyInputTypes

        open class Parent
        class Left : Parent()
        class Right : Parent()

        fun <T> unrestricted(a: T, b: T) {}
        fun <@OnlyInputTypes T> restricted(a: T, b: T) {}

        fun test(left: Left, right: Right) {
            unrestricted(left, right)
            restricted(left, right)
        }
        """], expecting: [.error("KSWIFTK-SEMA-0002", containing: "No viable overload")], includeStdlib: false)
        let range = try #require(ctx.errorDiagnostics.first?.primaryRange)
        #expect(ctx.sourceManager.lineColumn(of: range.start).line == 12)
    }

    @Test
    func acceptsAnExplicitlyTypedNullableAnyInput() throws {
        _ = try semaContext(from: [Self.annotation, """
        import kotlin.internal.OnlyInputTypes

        fun <@OnlyInputTypes T> restricted(a: T, b: T) {}

        fun test(known: String, erased: Any?) {
            restricted(known, erased)
            restricted(erased, known)
        }
        """], includeStdlib: false)
    }
}
