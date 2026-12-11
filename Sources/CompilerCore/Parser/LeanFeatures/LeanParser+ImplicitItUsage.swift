import Foundation

extension LeanParser {
    /// Serialized expression kinds shared with `ParserProofs.ImplicitItUsage`.
    enum ImplicitItExpressionKind: UInt64 {
        case stringTemplate = 1
        case nameRef = 2
        case forExpr = 3
        case whileExpr = 4
        case doWhileExpr = 5
        case localDecl = 6
        case localAssign = 7
        case memberAssign = 8
        case safeMemberAssign = 9
        case indexedAssign = 10
        case call = 11
        case memberCall = 12
        case indexedAccess = 13
        case binary = 14
        case whenExpr = 15
        case returnExpr = 16
        case ifExpr = 17
        case tryExpr = 18
        case unaryExpr = 19
        case isCheck = 20
        case asCast = 21
        case nullAssert = 22
        case safeMemberCall = 23
        case compoundAssign = 24
        case indexedCompoundAssign = 25
        case memberCompoundAssign = 26
        case throwExpr = 27
        case lambdaLiteral = 28
        case objectLiteral = 29
        case callableRef = 30
        case localFunDecl = 31
        case localNominalDecl = 32
        case blockExpr = 33
        case superRef = 34
        case thisRef = 35
        case inExpr = 36
        case notInExpr = 37
        case destructuringDecl = 38
        case forDestructuringExpr = 39
        case breakExpr = 40
        case continueExpr = 41
        case intLiteral = 42
        case longLiteral = 43
        case uintLiteral = 44
        case ulongLiteral = 45
        case floatLiteral = 46
        case doubleLiteral = 47
        case charLiteral = 48
        case nullLiteral = 49
        case boolLiteral = 50
        case stringLiteral = 51
    }

    static let implicitItReferenceFlag: UInt64 = 1
    static let implicitItLambdaImplicitFlag: UInt64 = 2
    static let implicitItLambdaExplicitItFlag: UInt64 = 4

    /// Runs the typed Lean graph scan. The input rows use the contract documented
    /// in `ParserProofs/Runtime/ImplicitItUsage.lean`; node zero is the root.
    static func implicitItUsage(words: [UInt64]) -> Bool? {
        guard let result = runScan(ImplicitItUsageInput(words: words)), result.valid != 0 else {
            return nil
        }
        return result.usesImplicitIt != 0
    }
}
