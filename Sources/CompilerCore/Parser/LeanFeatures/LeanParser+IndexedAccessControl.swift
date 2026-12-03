import Foundation

enum LeanIndexedAccessStage: UInt8 {
    case start = 0, afterExpression, afterComma, finish, done
}

enum LeanIndexedAccessAction: UInt8 {
    case invalid = 0, parseExpression, consumeComma, finish, accept, reject
}

extension LeanParser {
    private typealias IndexedAccessStepCall = @convention(c) (UInt8, UInt8, UInt8, UInt8, UInt8) -> UInt64



    static func indexedAccessStep(
        stage: LeanIndexedAccessStage,
        atClose: Bool,
        atComma: Bool,
        parseSucceeded: Bool,
        hasIndices: Bool,
        diagnostics: DiagnosticEngine?,
        range: SourceRange?
    ) -> (LeanIndexedAccessAction, LeanIndexedAccessStage)? {
        guard let packed = runWordBatch([IndexedAccessControlInput(
            stage: stage.rawValue, atClose: atClose ? 1 : 0, atComma: atComma ? 1 : 0,
            parseSucceeded: parseSucceeded ? 1 : 0, hasIndices: hasIndices ? 1 : 0
        )])?.first?.packed else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        let actionCode = packed % 256
        let stageCode = packed / 256
        guard packed != UInt64.max, stageCode <= UInt64(UInt8.max),
              let action = LeanIndexedAccessAction(rawValue: UInt8(actionCode)),
              let next = LeanIndexedAccessStage(rawValue: UInt8(stageCode))
        else {
            reportUnavailable(diagnostics, at: range)
            return nil
        }
        return (action, next)
    }
}
