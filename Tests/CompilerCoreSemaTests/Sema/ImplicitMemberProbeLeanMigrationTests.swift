#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct ImplicitMemberProbeLeanMigrationTests {
    private func shape(
        _ expressionKind: ImplicitMemberProbeExpressionKind,
        binaryOperator: ImplicitMemberProbeBinaryOperator = .notBinary,
        unaryOperator: ImplicitMemberProbeUnaryOperator = .notUnary,
        unaryOperandKind: ImplicitMemberProbeExpressionKind = .other
    ) -> ImplicitMemberProbeArgumentShape {
        ImplicitMemberProbeArgumentShape(
            expressionKind: expressionKind,
            binaryOperator: binaryOperator,
            unaryOperator: unaryOperator,
            unaryOperandKind: unaryOperandKind
        )
    }

    private func methods(
        _ shapes: [ImplicitMemberProbeArgumentShape]
    ) -> [ImplicitMemberProbeAcquisitionMethod] {
        LeanParser.implicitMemberProbeAcquisitionMethods(shapes: shapes)
    }

    @Test
    func literalShapesSelectInferenceInInputOrder() {
        let literalKinds: [ImplicitMemberProbeExpressionKind] = [
            .intLiteral, .longLiteral, .uintLiteral, .ulongLiteral,
            .floatLiteral, .doubleLiteral, .charLiteral, .nullLiteral,
            .boolLiteral, .stringLiteral,
        ]
        #expect(methods(literalKinds.map { shape($0) }) == literalKinds.map { _ in .inferLiteral })
    }

    @Test
    func nameReferenceAndStringTemplateSelectTheirDedicatedMethods() {
        #expect(methods([
            shape(.nameRef),
            shape(.stringTemplate),
        ]) == [
            .inferNameRefThenCompanion,
            .stringType,
        ])
    }

    @Test
    func exactlyBooleanBinaryOperatorsSelectBooleanType() {
        let booleanOperators: [ImplicitMemberProbeBinaryOperator] = [
            .equal, .notEqual, .identityEqual, .notIdentityEqual,
            .lessThan, .lessOrEqual, .greaterThan, .greaterOrEqual,
            .logicalAnd, .logicalOr,
        ]
        let nonBooleanOperators: [ImplicitMemberProbeBinaryOperator] = [
            .add, .subtract, .multiply, .divide, .modulo,
            .elvis, .rangeTo, .rangeUntil, .downTo, .step,
            .bitwiseAnd, .bitwiseOr, .bitwiseXor, .shl, .shr, .ushr,
        ]
        #expect(methods(booleanOperators.map { shape(.binary, binaryOperator: $0) }) == booleanOperators.map { _ in .booleanType })
        #expect(methods(nonBooleanOperators.map { shape(.binary, binaryOperator: $0) }) == nonBooleanOperators.map { _ in .unavailable })
    }

    @Test
    func signedIntegerUnaryShapeRequiresSignedOperatorAndIntOperand() {
        #expect(methods([
            shape(.unaryExpr, unaryOperator: .unaryPlus, unaryOperandKind: .intLiteral),
            shape(.unaryExpr, unaryOperator: .unaryMinus, unaryOperandKind: .intLiteral),
            shape(.unaryExpr, unaryOperator: .unaryPlus, unaryOperandKind: .longLiteral),
            shape(.unaryExpr, unaryOperator: .logicalNot, unaryOperandKind: .intLiteral),
        ]) == [
            .inferSignedIntegerUnary,
            .inferSignedIntegerUnary,
            .unavailable,
            .unavailable,
        ])
    }

    @Test
    func mixedBatchPreservesArgumentOrder() {
        #expect(methods([
            shape(.boolLiteral),
            shape(.nameRef),
            shape(.binary, binaryOperator: .lessThan),
            shape(.unaryExpr, unaryOperator: .unaryMinus, unaryOperandKind: .intLiteral),
            shape(.stringTemplate),
            shape(.other),
        ]) == [
            .inferLiteral,
            .inferNameRefThenCompanion,
            .booleanType,
            .inferSignedIntegerUnary,
            .stringType,
            .unavailable,
        ])
    }

    @Test
    func irrelevantOperatorFieldsDoNotChangeUnrelatedExpressionKinds() {
        #expect(methods([
            shape(.other, binaryOperator: .equal, unaryOperator: .unaryMinus, unaryOperandKind: .intLiteral),
            shape(.stringTemplate, binaryOperator: .equal, unaryOperator: .unaryMinus, unaryOperandKind: .intLiteral),
        ]) == [
            .unavailable,
            .stringType,
        ])
    }
}
#endif
