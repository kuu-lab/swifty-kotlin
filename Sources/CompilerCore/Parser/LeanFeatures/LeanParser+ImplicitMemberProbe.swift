import Foundation

enum ImplicitMemberProbeExpressionKind: UInt64 {
    case other = 0
    case intLiteral = 1
    case longLiteral = 2
    case uintLiteral = 3
    case ulongLiteral = 4
    case floatLiteral = 5
    case doubleLiteral = 6
    case charLiteral = 7
    case nullLiteral = 8
    case boolLiteral = 9
    case stringLiteral = 10
    case stringTemplate = 11
    case nameRef = 12
    case binary = 13
    case unaryExpr = 14
}

enum ImplicitMemberProbeBinaryOperator: UInt64 {
    case notBinary = 0
    case add = 1
    case subtract = 2
    case multiply = 3
    case divide = 4
    case modulo = 5
    case equal = 6
    case notEqual = 7
    case identityEqual = 8
    case notIdentityEqual = 9
    case lessThan = 10
    case lessOrEqual = 11
    case greaterThan = 12
    case greaterOrEqual = 13
    case logicalAnd = 14
    case logicalOr = 15
    case elvis = 16
    case rangeTo = 17
    case rangeUntil = 18
    case downTo = 19
    case step = 20
    case bitwiseAnd = 21
    case bitwiseOr = 22
    case bitwiseXor = 23
    case shl = 24
    case shr = 25
    case ushr = 26
}

enum ImplicitMemberProbeUnaryOperator: UInt64 {
    case notUnary = 0
    case logicalNot = 1
    case unaryPlus = 2
    case unaryMinus = 3
}

struct ImplicitMemberProbeArgumentShape: Equatable {
    let expressionKind: ImplicitMemberProbeExpressionKind
    let binaryOperator: ImplicitMemberProbeBinaryOperator
    let unaryOperator: ImplicitMemberProbeUnaryOperator
    let unaryOperandKind: ImplicitMemberProbeExpressionKind
}

enum ImplicitMemberProbeAcquisitionMethod: UInt64 {
    case unavailable = 0
    case inferLiteral = 1
    case inferNameRefThenCompanion = 2
    case stringType = 3
    case booleanType = 4
    case inferSignedIntegerUnary = 5
}

extension LeanParser {
    static func implicitMemberProbeAcquisitionMethods(
        shapes: [ImplicitMemberProbeArgumentShape]
    ) -> [ImplicitMemberProbeAcquisitionMethod] {
        guard !shapes.isEmpty else { return [] }
        let rows = shapes.map {
            ImplicitMemberProbeInput(
                expressionKind: $0.expressionKind.rawValue,
                binaryOperator: $0.binaryOperator.rawValue,
                unaryOperator: $0.unaryOperator.rawValue,
                unaryOperandKind: $0.unaryOperandKind.rawValue
            )
        }
        let results = requireLeanResult(runWordBatch(rows))
        precondition(results.count == shapes.count, "Lean implicit-member probe dropped input-order results")
        return results.map {
            requireLeanResult(ImplicitMemberProbeAcquisitionMethod(rawValue: $0.acquisitionMethod))
        }
    }
}
